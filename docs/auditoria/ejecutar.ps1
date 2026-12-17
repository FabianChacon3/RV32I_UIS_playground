param([string]$Salida = 'Resultados')
$ErrorActionPreference = 'Stop'
$auditRoot = $PSScriptRoot
$delivery = Join-Path (Split-Path $auditRoot -Parent) 'historico\monociclo'
$runRoot = [IO.Path]::GetFullPath((Join-Path $auditRoot $Salida))
if (-not $runRoot.StartsWith($auditRoot + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'La salida debe estar dentro de Auditoria.' }
foreach ($toolName in 'xvlog','xelab','xsim') { Get-Command $toolName -ErrorAction Stop | Out-Null }
New-Item -ItemType Directory -Path $runRoot -Force | Out-Null
Copy-Item -LiteralPath (Join-Path $delivery 'Simu\program_ram0.mem'),(Join-Path $delivery 'Simu\program_ram1.mem'),(Join-Path $delivery 'Simu\program_ram2.mem'),(Join-Path $delivery 'Simu\program_ram3.mem') -Destination $runRoot
$sources = @(Get-ChildItem -LiteralPath (Join-Path $delivery 'Modulos') -Filter '*.v' | Sort-Object Name | ForEach-Object { $_.FullName })
$sources += @(Get-ChildItem -LiteralPath (Join-Path $delivery 'Simu') -Filter '*.v' | Sort-Object Name | ForEach-Object { $_.FullName })
$auditFailed = $false
Push-Location $runRoot
try {
    & xvlog @sources -log compile.log
    if ($LASTEXITCODE -ne 0) { throw 'Fallo de compilacion; ver compile.log.' }
    & xvlog -sv (Join-Path $auditRoot 'tb_auditoria.sv') -log compile_auditoria.log
    if ($LASTEXITCODE -ne 0) { throw 'Fallo de compilacion; ver compile_auditoria.log.' }
    foreach ($top in 'tb_regfile','tb_RV32_run','tb_RV32_loader','tb_auditoria') {
        & xelab $top -s $top -debug typical -log ($top + '_elaborate.log')
        if ($LASTEXITCODE -ne 0) { throw ('Fallo de elaboracion: ' + $top) }
        $tcl = @(('log_wave /' + $top + '/*'), 'run 3 us', 'quit')
        Set-Content -LiteralPath ($top + '.tcl') -Value $tcl -Encoding ASCII
        & xsim $top -tclbatch ($top + '.tcl') -log ($top + '_simulate.log')
        $transcript = Get-Content -LiteralPath ($top + '_simulate.log') -Raw
        if ($top -eq 'tb_auditoria') {
            if ($transcript -match 'AUDIT_SUMMARY checks=(\d+) passed=(\d+) failed=(\d+)') {
                Write-Output ('Resultado funcional: ' + $Matches[0])
                if ([int]$Matches[3] -gt 0) { $auditFailed = $true }
                elseif ($LASTEXITCODE -ne 0 -or $transcript -match 'Fatal:|ERROR:' -or $transcript -notmatch 'TEST_PASS') { throw 'Resumen sin fallos pero corrida sin PASS valido.' }
            } else { throw 'Auditoria incompleta: falta AUDIT_SUMMARY.' }
        } elseif ($LASTEXITCODE -ne 0 -or $transcript -match 'Fatal:|ERROR:') {
            throw ('Error en banco original: ' + $top)
        }
    }
    if ($auditFailed) { throw 'AUDIT_FAIL: se reprodujeron defectos del RTL; ver tb_auditoria_simulate.log.' }
} finally { Pop-Location }
