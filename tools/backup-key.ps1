# Exports the signing key as a password-protected .pfx (double-click it on
# another PC to restore). You type the password; it is not stored anywhere.
$cert = Get-ChildItem Cert:\CurrentUser\My | Where-Object { $_.Subject -eq "CN=Everhour Widget Releases" -and $_.HasPrivateKey } | Select-Object -First 1
if (-not $cert) { Write-Host "The signing key isn't in this Windows account." -ForegroundColor Red; exit 1 }
Add-Type -AssemblyName System.Windows.Forms
$d = New-Object System.Windows.Forms.SaveFileDialog
$d.Title = "Save the signing key backup"; $d.Filter = "Key backup (*.pfx)|*.pfx"; $d.FileName = "Everhour Widget signing key.pfx"
$d.InitialDirectory = [Environment]::GetFolderPath("MyDocuments")
if ($d.ShowDialog() -ne "OK") { Write-Host "Nothing saved."; exit }
if ($d.FileName.StartsWith((Split-Path $PSScriptRoot), [StringComparison]::OrdinalIgnoreCase)) { Write-Host "Not in the project folder - it is published. Choose another place." -ForegroundColor Red; exit 1 }
$a = Read-Host "Choose a password (12 characters or more)" -AsSecureString
$b = Read-Host "Same password again" -AsSecureString
$pa = [Net.NetworkCredential]::new("", $a).Password; $pb = [Net.NetworkCredential]::new("", $b).Password
if ($pa -cne $pb) { Write-Host "The two passwords differ. Nothing saved." -ForegroundColor Red; exit 1 }
if ($pa.Length -lt 12) { Write-Host "Too short. Nothing saved." -ForegroundColor Red; exit 1 }
Export-PfxCertificate -Cert $cert -FilePath $d.FileName -Password $a -CryptoAlgorithmOption AES256_SHA256 | Out-Null
Write-Host "Saved: $($d.FileName)" -ForegroundColor Green
Write-Host "Keep it and the password in a safe place, e.g. your company password manager."
