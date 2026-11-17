# Elevated helper for the Legion Power Mode StreamDock plugin.
# Runs via a Scheduled Task (RunLevel = Highest) and exposes the
# LENOVO_GAMEZONE_DATA WMI power-mode interface over a named pipe,
# so the non-elevated plugin process never has to touch WMI directly.
#
# Protocol (one line in, one line out, per connection):
#   "GET"       -> "OK <1|2|3>" | "ERR <message>"
#   "SET <n>"   -> "OK"         | "ERR <message>"
# where 1=Quiet, 2=Balance, 3=Performance (LENOVO_GAMEZONE_DATA convention).

$ErrorActionPreference = 'Stop'
$PipeName = 'igorcretu-legion-powermode'

function Get-GameZoneInstance {
    return Get-CimInstance -Namespace 'root\WMI' -ClassName 'LENOVO_GAMEZONE_DATA'
}

function Get-PowerMode {
    $instance = Get-GameZoneInstance
    $result = Invoke-CimMethod -InputObject $instance -MethodName 'GetSmartFanMode'
    return [int]$result.Data
}

function Set-PowerMode([int]$Mode) {
    $instance = Get-GameZoneInstance
    Invoke-CimMethod -InputObject $instance -MethodName 'SetSmartFanMode' -Arguments @{ Data = $Mode } | Out-Null
}

function Handle-Command([string]$Line) {
    $Line = $Line.Trim()
    try {
        if ($Line -eq 'GET') {
            return "OK $(Get-PowerMode)"
        }
        # Only the three modes the plugin cycles through. 255 (Custom) can be read back but is not settable here.
        if ($Line -match '^SET ([123])$') {
            Set-PowerMode ([int]$Matches[1])
            return 'OK'
        }
        return "ERR unknown command: $Line"
    } catch {
        return "ERR $($_.Exception.Message)"
    }
}

# The helper runs elevated (High integrity). Named pipes it creates default to a
# DACL that non-elevated processes of the SAME user cannot connect to (Windows
# Mandatory Integrity Control), so grant Authenticated Users explicit ReadWrite —
# same approach Lenovo Legion Toolkit's own IPC server uses for its pipe.
$identity = New-Object System.Security.Principal.SecurityIdentifier([System.Security.Principal.WellKnownSidType]::AuthenticatedUserSid, $null)
$pipeSecurity = New-Object System.IO.Pipes.PipeSecurity
$pipeSecurity.AddAccessRule((New-Object System.IO.Pipes.PipeAccessRule($identity, [System.IO.Pipes.PipeAccessRights]::ReadWrite, [System.Security.AccessControl.AccessControlType]::Allow)))

function New-Pipe {
    return New-Object System.IO.Pipes.NamedPipeServerStream(
        $PipeName, [System.IO.Pipes.PipeDirection]::InOut, 1,
        [System.IO.Pipes.PipeTransmissionMode]::Byte, [System.IO.Pipes.PipeOptions]::Asynchronous,
        0, 0, $pipeSecurity)
}

# One pipe instance for the whole run, Disconnect()ed between clients. Disposing and recreating it
# per client leaves a short window with no pipe at all, in which a client's connect fails outright.
$pipe = New-Pipe
while ($true) {
    $healthy = $true
    try {
        $pipe.WaitForConnection()
        $reader = New-Object System.IO.StreamReader($pipe)
        $writer = New-Object System.IO.StreamWriter($pipe)
        $writer.AutoFlush = $true

        # This loop serves one client at a time and the pipe is open to every authenticated user, so a
        # client that connects and never sends anything must not be able to hold it forever.
        $readTask = $reader.ReadLineAsync()
        $line = if ($readTask.Wait(2000)) { $readTask.Result } else { $null }
        if ($null -ne $line) {
            $response = Handle-Command $line
            $writer.WriteLine($response)
            # Disconnect() discards data the client has not read yet. The client closes its end right
            # after reading the reply, which completes this read; give it a moment to do so.
            [void]$reader.ReadLineAsync().Wait(1000)
        }
    } catch {
        # Client went away mid-request or similar transient pipe error — just move on.
        $healthy = $false
    }
    # (the reader/writer are deliberately not disposed: that would close the pipe itself)
    if ($healthy) {
        try { $pipe.Disconnect() } catch { $healthy = $false }
    }
    if (-not $healthy) {
        try { $pipe.Dispose() } catch { }
        $pipe = New-Pipe
    }
}
