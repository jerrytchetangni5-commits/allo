param(
  [string]$DeviceId
)

$envFile = Join-Path $PSScriptRoot '.env'
if (-not (Test-Path $envFile)) {
  throw "Fichier .env introuvable. Copie .env.example vers .env puis remplis la clé publishable."
}

$values = @{}
Get-Content $envFile | ForEach-Object {
  if ($_ -match '^\s*([^#=]+)=(.*)$') {
    $values[$matches[1].Trim()] = $matches[2].Trim()
  }
}

$flutterArgs = @('run')
if ($DeviceId) {
  $flutterArgs += @('-d', $DeviceId)
}
foreach ($key in @('SUPABASE_URL', 'SUPABASE_ANON_KEY', 'API_BASE_URL')) {
  if ($values.ContainsKey($key)) {
    $flutterArgs += @('--dart-define', "$key=$($values[$key])")
  }
}

Write-Host "Lancement Flutter avec dart-defines : $($flutterArgs -join ' ')"
flutter @flutterArgs
