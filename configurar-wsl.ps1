# Script para configurar WSL con Ansible
# Uso: .\configurar-wsl.ps1

Write-Host "==================================" -ForegroundColor Cyan
Write-Host "  Configuracion de WSL + Ansible" -ForegroundColor Cyan
Write-Host "==================================" -ForegroundColor Cyan
Write-Host ""

# Verificar si WSL esta instalado
Write-Host "[1/5] Verificando WSL..." -ForegroundColor Yellow
if (Get-Command wsl -ErrorAction SilentlyContinue) {
    $wslStatus = wsl -l -v 2>&1
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  [OK] WSL instalado" -ForegroundColor Green
    } else {
        Write-Host "  [ERROR] WSL no configurado correctamente" -ForegroundColor Red
        Write-Host "  Ejecuta: wsl --install" -ForegroundColor Yellow
        Write-Host "  Despues reinicia y vuelve a ejecutar este script" -ForegroundColor Yellow
        exit 1
    }
} else {
    Write-Host "  [ERROR] WSL no encontrado" -ForegroundColor Red
    Write-Host "  Ejecuta: wsl --install" -ForegroundColor Yellow
    Write-Host "  (Requiere reiniciar despues)" -ForegroundColor Yellow
    exit 1
}
Write-Host ""

# Verificar si Ansible ya esta instalado
Write-Host "[2/5] Verificando Ansible en WSL..." -ForegroundColor Yellow
$ansibleCheck = wsl -d Ubuntu bash -c "command -v ansible" 2>$null
if ($ansibleCheck) {
    $ansibleVersion = wsl -d Ubuntu ansible --version 2>$null | Select-Object -First 1
    Write-Host "  [OK] Ansible ya instalado: $ansibleVersion" -ForegroundColor Green
    $ansibleInstalled = $true
} else {
    Write-Host "  [INFO] Ansible no encontrado en WSL" -ForegroundColor Yellow
    $ansibleInstalled = $false
}
Write-Host ""

# Instalar Ansible si es necesario
if (!$ansibleInstalled) {
    Write-Host "[3/5] Instalando Ansible en WSL..." -ForegroundColor Yellow
    Write-Host "  Esto puede tardar unos minutos..." -ForegroundColor Cyan
    Write-Host ""
    wsl -d Ubuntu -e bash -c "sudo apt update && sudo apt install ansible -y"
    
    if ($LASTEXITCODE -ne 0) {
        Write-Host "  [ERROR] Fallo la instalacion de Ansible" -ForegroundColor Red
        exit 1
    }
    Write-Host "  [OK] Ansible instalado" -ForegroundColor Green
} else {
    Write-Host "[3/5] Ansible ya instalado, saltando..." -ForegroundColor Green
}
Write-Host ""

# Instalar sshpass
Write-Host "[4/5] Verificando sshpass..." -ForegroundColor Yellow
$sshpassCheck = wsl -d Ubuntu bash -c "command -v sshpass" 2>$null
if ($sshpassCheck) {
    Write-Host "  [OK] sshpass ya instalado" -ForegroundColor Green
} else {
    Write-Host "  [INFO] Instalando sshpass..." -ForegroundColor Yellow
    wsl -d Ubuntu bash -c "sudo apt install -y sshpass" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  [OK] sshpass instalado" -ForegroundColor Green
    } else {
        Write-Host "  [WARN] No se pudo instalar sshpass (opcional)" -ForegroundColor Yellow
    }
}
Write-Host ""

# Configurar claves SSH de Vagrant
Write-Host "[5/5] Configurando claves SSH de Vagrant..." -ForegroundColor Yellow

# Descargar clave si no existe
if (!(Test-Path "$env:USERPROFILE\.vagrant.d\insecure_private_key")) {
    Write-Host "  [INFO] Descargando clave privada de Vagrant..." -ForegroundColor Yellow
    New-Item -ItemType Directory -Path "$env:USERPROFILE\.vagrant.d" -Force | Out-Null
    Invoke-WebRequest -Uri "https://raw.githubusercontent.com/hashicorp/vagrant/main/keys/vagrant" -OutFile "$env:USERPROFILE\.vagrant.d\insecure_private_key" 2>$null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  [OK] Clave descargada" -ForegroundColor Green
    } else {
        Write-Host "  [WARN] No se pudo descargar la clave" -ForegroundColor Yellow
    }
} else {
    Write-Host "  [OK] Clave ya existe en Windows" -ForegroundColor Green
}

# Copiar clave a WSL con permisos correctos
$keyCheck = wsl -d Ubuntu bash -c "test -f ~/.ssh/vagrant_key && echo 'exists'" 2>$null
if (!$keyCheck) {
    Write-Host "  [INFO] Copiando clave a WSL..." -ForegroundColor Yellow
    wsl -d Ubuntu bash -c "mkdir -p ~/.ssh && cp /mnt/c/Users/$env:USERNAME/.vagrant.d/insecure_private_key ~/.ssh/vagrant_key && chmod 600 ~/.ssh/vagrant_key" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "  [OK] Clave copiada a WSL" -ForegroundColor Green
    }
} else {
    Write-Host "  [OK] Clave ya existe en WSL" -ForegroundColor Green
}
Write-Host ""

# Configurar Ubuntu como predeterminada
Write-Host "Configurando Ubuntu como distribucion WSL predeterminada..." -ForegroundColor Cyan
wsl --set-default Ubuntu

Write-Host ""
Write-Host "==================================" -ForegroundColor Cyan
Write-Host "  [EXITO] WSL configurado!" -ForegroundColor Green
Write-Host "==================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Herramientas instaladas:" -ForegroundColor Yellow
$ansibleVersion = wsl -d Ubuntu ansible --version 2>$null | Select-Object -First 1
Write-Host "  - $ansibleVersion" -ForegroundColor White
Write-Host "  - sshpass (autenticacion SSH)" -ForegroundColor White
Write-Host "  - Clave SSH de Vagrant configurada" -ForegroundColor White
Write-Host ""
Write-Host "Siguiente paso: Ejecuta .\instalar.ps1 para verificar todo" -ForegroundColor Yellow
Write-Host ""
