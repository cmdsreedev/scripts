# PowerShell script to schedule pi-backup.sh weekly at 6 AM, wake PC, and handle missed runs

$TaskName = "PiBackupWeekly"
$ScriptPath = "d:\Projects\scripts\pi-backup.sh"
$Action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -Command `\"wsl bash '$ScriptPath'\"""
$Trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 6:00am
$Settings = New-ScheduledTaskSettingsSet -WakeToRun -AllowStartIfOnBatteries -StartWhenAvailable

# Remove existing scheduled task if it exists
if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
}

# Register the scheduled task
Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Settings $Settings -Description "Weekly Pi backup at 6 AM"

# Add logic to check last run and re-run if missed
$CheckScript = @"
$task = Get-ScheduledTask -TaskName '$TaskName'
$lastRun = (Get-ScheduledTaskInfo -TaskName '$TaskName').LastRunTime
if ((Get-Date) -gt $lastRun.AddDays(7)) {
    Start-ScheduledTask -TaskName '$TaskName'
}
"@
$CheckScriptPath = "d:\Projects\scripts\check-pi-backup.ps1"
Set-Content -Path $CheckScriptPath -Value $CheckScript

# Remove existing check task if it exists
$CheckTaskName = "${TaskName}Check"
if (Get-ScheduledTask -TaskName $CheckTaskName -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $CheckTaskName -Confirm:$false
}

# Schedule daily check at 6:10 AM to ensure backup runs if missed
$CheckAction = New-ScheduledTaskAction -Execute "powershell.exe" -Argument "-NoProfile -WindowStyle Hidden -File `\"$CheckScriptPath\"""
$CheckTrigger = New-ScheduledTaskTrigger -Daily -At 6:10am
Register-ScheduledTask -TaskName $CheckTaskName -Action $CheckAction -Trigger $CheckTrigger -Settings $Settings -Description "Check Pi backup weekly run"

# Note: To hibernate after backup, add this to the end of pi-backup.sh:
# powershell.exe -Command "Start-Sleep -Seconds 60; Stop-Computer -Hibernate"
