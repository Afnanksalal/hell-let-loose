# Runs the render-check harness in a real window under a hard timeout and kills only its own
# process tree. Screenshots land in -Out (default D:\hll-genai\qa\run).
#   powershell -File tools\qa\run_render_check.ps1 -Out D:\hll-genai\qa\after -Only rooms
param(
	[string]$Out = "D:\hll-genai\qa\run",
	[string]$Only = "",
	[int]$TimeoutSeconds = 300,
	[string]$Godot = "D:\Development Tools\Godot\4.7.2\godot.cmd"
)
$project = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$userArgs = @("--out", $Out)
if ($Only -ne "") { $userArgs += @("--only", $Only) }
$log = Join-Path $env:TEMP "hll_render_check.log"
$godotArgs = @("--path", $project, "--resolution", "1280x720", "--script", "res://tools/qa/render_check.gd", "--") + $userArgs
$p = Start-Process $Godot -ArgumentList $godotArgs -PassThru -WindowStyle Minimized -RedirectStandardOutput $log -RedirectStandardError "$log.err"
if (-not $p.WaitForExit($TimeoutSeconds * 1000)) {
	taskkill /PID $p.Id /T /F | Out-Null
	Write-Output "render_check: killed after $TimeoutSeconds s"
}
Get-Content $log -Tail 5
Select-String -Path $log, "$log.err" -Pattern "ERROR|SCRIPT ERROR|resources still in use" | Select-Object -First 20
