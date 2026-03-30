$ErrorActionPreference = "Stop"

$PiHost = "sree@192.168.2.2"
$BackupDir = "D:\PiBackups"
$Keep = 10
$LogFile = Join-Path $BackupDir "backup-pi.log"

if (!(Test-Path $BackupDir)) {
    New-Item -ItemType Directory -Path $BackupDir | Out-Null
}

$Date = Get-Date -Format "yyyyMMdd_HHmmss"
$TempFile = Join-Path $BackupDir "pi_backup_$Date.img.gz.part"
$FinalFile = Join-Path $BackupDir "pi_backup_$Date.img.gz"
$BackupSucceeded = $false

function Write-Log {
    param([string]$Message)
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    "$timestamp  $Message" | Tee-Object -FilePath $LogFile -Append
}

function Cleanup-PartFile {
    if (Test-Path $TempFile) {
        Remove-Item $TempFile -Force -ErrorAction SilentlyContinue
    }
}

try {

    Write-Progress -Activity "Pi Backup" -Status "Starting backup..." -PercentComplete 0
    Write-Log "Starting backup to $FinalFile"
    Write-Host "[INFO] The backup process has started. This may take a long time depending on the size of your SD card and network speed."
    Write-Progress -Activity "Pi Backup" -Status "Backing up Pi..." -PercentComplete 30

    # Use dd for full disk image (all blocks, including unused)
    $diskSizeGB = 28
    $remoteCmd = "ionice -c2 -n7 nice -n 19 sudo dd if=/dev/sda bs=4M | pv -s ${diskSizeGB}G"
    $cmd = "ssh $PiHost $remoteCmd | gzip -1"
    Write-Log "DEBUG: Running command: $cmd > $TempFile"

    # Start the process and capture stderr for progress
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "cmd.exe"
    $psi.Arguments = "/c $cmd > `"$TempFile`""
    $psi.RedirectStandardError = $true
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi
    $process.Start() | Out-Null

    # Read pv progress from stderr and update Write-Progress
    while (-not $process.HasExited) {
        if ($process.StandardError.Peek() -ge 0) {
            $line = $process.StandardError.ReadLine()
            if ($line -match "(\\d+)%") {
                $percent = [int]$matches[1]
                Write-Progress -Activity 'Pi Backup' -Status "Backing up Pi... ($percent%)" -PercentComplete $percent
            }
        } else {
            Start-Sleep -Milliseconds 500
        }
    }
    # Read any remaining lines after process exits
    while ($process.StandardError.Peek() -ge 0) {
        $line = $process.StandardError.ReadLine()
        if ($line -match "(\\d+)%") {
            $percent = [int]$matches[1]
            Write-Progress -Activity 'Pi Backup' -Status "Backing up Pi... ($percent%)" -PercentComplete $percent
        }
    }
    $exitCode = $process.ExitCode
    if ($exitCode -ne 0) {
        Write-Log "ERROR: Backup process exited with code $exitCode"
        throw "Backup process failed with exit code $exitCode"
    }

    if (Test-Path $TempFile) {
        $fileSize = (Get-Item $TempFile).Length
        Write-Log "DEBUG: TempFile size: $fileSize bytes"
    } else {
        Write-Log "DEBUG: TempFile not created."
    }

    if (!(Test-Path $TempFile) -or ((Get-Item $TempFile).Length -eq 0)) {
        Write-Progress -Activity "Pi Backup" -Status "Backup failed." -PercentComplete 100
        throw 'Backup failed: No output file created.'
    }

    Write-Progress -Activity "Pi Backup" -Status "Finalizing backup..." -PercentComplete 60
    Move-Item $TempFile $FinalFile -Force
    Write-Log "Backup complete: $FinalFile"

    Write-Progress -Activity "Pi Backup" -Status "Pruning old backups..." -PercentComplete 80
    $files = Get-ChildItem -Path $BackupDir -Filter "pi_backup_*.img.gz" |
        Sort-Object LastWriteTime -Descending

    if ($files.Count -gt $Keep) {
        $files | Select-Object -Skip $Keep | Remove-Item -Force
        Write-Log "Pruned old backups, keeping newest $Keep"
    }
    else {
        Write-Log "No pruning needed"
    }

    Write-Progress -Activity "Pi Backup" -Status "Backup complete." -PercentComplete 100
    Start-Sleep -Seconds 2
    Write-Progress -Activity "Pi Backup" -Completed -Status "Backup complete."
    $BackupSucceeded = $true
}
catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    Cleanup-PartFile
    # Send failure notification (toast)
    try {
        [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
        $template = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02)
        $toastXml = $template
        $toastXml.GetElementsByTagName("text")[0].AppendChild($toastXml.CreateTextNode("Pi Backup Failed")) | Out-Null
        $toastXml.GetElementsByTagName("text")[1].AppendChild($toastXml.CreateTextNode("Check backup log for details.")) | Out-Null
        $toast = [Windows.UI.Notifications.ToastNotification]::new($toastXml)
        $notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier("PiBackupScript")
        $notifier.Show($toast)
    } catch {}
    exit 1
}

# Summary log and notification
function Send-NtfyNotification {
    param(
        [string]$Title,
        [string]$Message
    )
    try {
        $uri = "https://ntfy.sh/pibackup-wC457USeDJ"
        $headers = @{ "Title" = $Title }
        Invoke-RestMethod -Uri $uri -Method Post -Body $Message -Headers $headers -ErrorAction SilentlyContinue
    } catch {}
}

if ($BackupSucceeded) {
    Write-Log "Backup succeeded."
    # Send success notification (toast)
    try {
        [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
        $template = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02)
        $toastXml = $template
        $toastXml.GetElementsByTagName("text")[0].AppendChild($toastXml.CreateTextNode("Pi Backup Succeeded")) | Out-Null
        $toastXml.GetElementsByTagName("text")[1].AppendChild($toastXml.CreateTextNode("Backup completed successfully.")) | Out-Null
        $toast = [Windows.UI.Notifications.ToastNotification]::new($toastXml)
        $notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier("PiBackupScript")
        $notifier.Show($toast)
    } catch {}
    # Send ntfy.sh notification
    Send-NtfyNotification -Title "Pi Backup Succeeded" -Message "Backup completed successfully on $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')."
    # Hibernate after short delay
    Start-Sleep -Seconds 60
    Write-Log "Hibernating computer using rundll32.exe powrprof.dll,SetSuspendState 0,1,0"
    rundll32.exe powrprof.dll,SetSuspendState 0,1,0
} else {
    Write-Log "Backup failed."
    # Send ntfy.sh notification for failure
    Send-NtfyNotification -Title "Pi Backup Failed" -Message "Backup failed on $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'). Check logs."
}
finally {
    if ($BackupSucceeded) {
        Write-Log "Backup succeeded, putting PC to sleep"
        Start-Sleep -Seconds 15
        rundll32.exe powrprof.dll,SetSuspendState 0,1,0
    }
    else {
        Write-Log "Backup failed, PC will stay awake"
    }
}