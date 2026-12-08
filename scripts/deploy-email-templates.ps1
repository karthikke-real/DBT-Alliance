<#
Deploys EmailTemplates_Retrieved to an org, replacing {{IA_BASE_URL}} with that org's
site base URL from scripts/email-logo-baseurls.json. The repo copy keeps the token.
Usage: ./scripts/deploy-email-templates.ps1 -Org DBTDEV [-ValidateOnly]
#>
param([Parameter(Mandatory)][string]$Org, [switch]$ValidateOnly)
$root = Split-Path $PSScriptRoot -Parent
$cfg  = Get-Content "$PSScriptRoot\email-logo-baseurls.json" -Raw | ConvertFrom-Json
$base = $cfg.$Org
if (-not $base -or $base -like 'TBD*') { throw "No base URL configured for '$Org' in email-logo-baseurls.json" }
$tmp = Join-Path $root '.tmp_email_deploy'
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
Copy-Item "$root\EmailTemplates_Retrieved" $tmp -Recurse
Get-ChildItem $tmp -Recurse -Filter *.email | % {
  $t = [IO.File]::ReadAllText($_.FullName).Replace('{{IA_BASE_URL}}', $base.TrimEnd('/'))
  [IO.File]::WriteAllText($_.FullName, $t, (New-Object Text.UTF8Encoding $false))
}
$a = @('project','deploy','start','--source-dir',$tmp,'-o',$Org)
if ($ValidateOnly) { $a += '--dry-run' }
try { & sf @a } finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
