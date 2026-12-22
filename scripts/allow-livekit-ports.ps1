# Autorise le serveur LiveKit local a recevoir le telephone sur le meme Wi-Fi.
#
# A lancer dans une fenetre PowerShell **en administrateur** :
#   powershell -ExecutionPolicy Bypass -File scripts\allow-livekit-ports.ps1
#
# Ouvre uniquement les ports du serveur LiveKit local :
#   * 7880 / 7881 en TCP : signalisation et media de secours ;
#   * 50000-50100 en UDP : media temps reel (defini dans var/livekit/livekit.yaml).

$ErrorActionPreference = 'Stop'

if (-not (Test-Connection -ComputerName 127.0.0.1 -Count 1 -Quiet)) {
  Write-Host "Verification impossible : machine injoignable ?" -ForegroundColor Yellow
}

$regles = @(
  @{ Nom = 'LiveKit HTTP'; Protocole = 'TCP'; Ports = '7880-7881' },
  @{ Nom = 'Allo backend'; Protocole = 'TCP'; Ports = '8000' },
  @{ Nom = 'LiveKit RTC UDP'; Protocole = 'UDP'; Ports = '50000-50100' }
)

foreach ($regle in $regles) {
  $existe = Get-NetFirewallRule -DisplayName $regle.Nom -ErrorAction SilentlyContinue
  if ($existe) {
    Write-Host "Deja presente : $($regle.Nom)" -ForegroundColor DarkGray
    continue
  }
  New-NetFirewallRule -DisplayName $regle.Nom -Direction Inbound -Action Allow `
    -Protocol $regle.Protocole -LocalPort ($regle.Ports -split '-' | ForEach-Object { [int]$_ }) | Out-Null
  Write-Host "Ouverte : $($regle.Nom) ($($regle.Protocole) $($regle.Ports))" -ForegroundColor Green
}

Write-Host "Termine. Le telephone du meme Wi-Fi peut joindre ce PC." -ForegroundColor Green
