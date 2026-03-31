# Instalador automático de requisitos
# Uso: Ejecuta como Administrador: .\instalar.ps1

param([switch]$SkipChoco)

Clear-Host
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host " Instalador de Requisitos" -ForegroundColor Cyan
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host ""

# Verificar privilegios de administrador
$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin) {
    Write-Host "ADVERTENCIA: No se detectaron privilegios de administrador" -ForegroundColor Yellow
    Write-Host "Algunas instalaciones pueden fallar" -ForegroundColor Yellow
    Write-Host ""
    $continue = Read-Host "Continuar de todos modos? (s/n)"
    if ($continue -ne "s") { exit }
}

# Función para verificar si un comando existe
function Test-Command {
    param($Command)
    try {
        if (Get-Command $Command -ErrorAction SilentlyContinue) { return $true }
    } catch { }
    return $false
}

# 1. Instalar Chocolatey
Write-Host "[1/5] Chocolatey" -ForegroundColor Yellow
if (-not $SkipChoco -and -not (Test-Command "choco")) {
    Write-Host "      Instalando Chocolatey..." -ForegroundColor Cyan
    try {
        Set-ExecutionPolicy Bypass -Scope Process -Force
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor 3072
        Invoke-Expression ((New-Object System.Net.WebClient).DownloadString('https://community.chocolatey.org/install.ps1'))
        $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")
        Write-Host "      [OK] Chocolatey instalado" -ForegroundColor Green
    } catch {
        Write-Host "      [ERROR] Fallo la instalacion de Chocolatey" -ForegroundColor Red
        Write-Host "      Descarga manual: https://chocolatey.org/install" -ForegroundColor Yellow
    }
} else {
    Write-Host "      [OK] Ya instalado" -ForegroundColor Green
}

# 2. Instalar VirtualBox
Write-Host ""
Write-Host "[2/5] VirtualBox" -ForegroundColor Yellow
if (-not (Test-Path "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe")) {
    Write-Host "      Instalando VirtualBox..." -ForegroundColor Cyan
    if (Test-Command "choco") {
        choco install virtualbox -y 2>&1 | Out-Null
        Write-Host "      [OK] VirtualBox instalado" -ForegroundColor Green
    } else {
        Write-Host "      [MANUAL] Descarga: https://www.virtualbox.org/wiki/Downloads" -ForegroundColor Yellow
    }
} else {
    Write-Host "      [OK] Ya instalado" -ForegroundColor Green
}

# 3. Instalar Terraform
Write-Host ""
Write-Host "[3/5] Terraform" -ForegroundColor Yellow
if (-not (Test-Command "terraform")) {
    Write-Host "      Instalando Terraform..." -ForegroundColor Cyan
    if (Test-Command "choco") {
        choco install terraform -y 2>&1 | Out-Null
        $env:Path = [System.Environment]::GetEnvironmentVariable("Path","Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path","User")
        Write-Host "      [OK] Terraform instalado" -ForegroundColor Green
    } else {
        Write-Host "      [MANUAL] Descarga: https://www.terraform.io/downloads" -ForegroundColor Yellow
    }
} else {
    Write-Host "      [OK] Ya instalado" -ForegroundColor Green
}

# 4. Verificar/Instalar WSL + Ubuntu
Write-Host ""
Write-Host "[4/5] WSL + Ubuntu" -ForegroundColor Yellow
$wslInstalled = $false
try {
    $wslList = wsl -l -v 2>&1
    if ($wslList -match "Ubuntu") {
        Write-Host "      [OK] WSL + Ubuntu ya instalado" -ForegroundColor Green
        $wslInstalled = $true
    }
} catch { }

if (-not $wslInstalled) {
    Write-Host "      Instalando WSL + Ubuntu..." -ForegroundColor Cyan
    try {
        wsl --install -d Ubuntu
        Write-Host "      [OK] WSL + Ubuntu instalado" -ForegroundColor Green
        Write-Host "      REINICIA Windows y ejecuta este script de nuevo" -ForegroundColor Yellow
    } catch {
        Write-Host "      [ERROR] Fallo la instalacion de WSL" -ForegroundColor Red
        Write-Host "      Ejecuta manualmente: wsl --install -d Ubuntu" -ForegroundColor Yellow
    }
}

# 5. Configurar WSL (Ansible + claves SSH)
Write-Host ""
Write-Host "[5/5] Ansible en WSL" -ForegroundColor Yellow
if ($wslInstalled) {
    Write-Host "      Instalando Ansible y configurando SSH..." -ForegroundColor Cyan
    
    # Instalar Ansible y sshpass
    wsl -d Ubuntu bash -c "sudo apt-get update >/dev/null 2>&1 && sudo apt-get install -y ansible sshpass >/dev/null 2>&1"
    
    # Descargar claves Vagrant
    wsl -d Ubuntu bash -c "mkdir -p ~/.ssh && chmod 700 ~/.ssh"
    wsl -d Ubuntu bash -c "curl -fsSL https://raw.githubusercontent.com/hashicorp/vagrant/main/keys/vagrant -o ~/.ssh/vagrant_key 2>/dev/null"
    wsl -d Ubuntu bash -c "curl -fsSL https://raw.githubusercontent.com/hashicorp/vagrant/main/keys/vagrant.pub -o ~/.ssh/vagrant_key.pub 2>/dev/null"
    wsl -d Ubuntu bash -c "chmod 600 ~/.ssh/vagrant_key && chmod 644 ~/.ssh/vagrant_key.pub"
    
    # Copiar claves a Windows
    $windowsSSH = "$env:USERPROFILE\.vagrant.d"
    if (-not (Test-Path $windowsSSH)) { New-Item -ItemType Directory -Path $windowsSSH | Out-Null }
    wsl -d Ubuntu bash -c "cat ~/.ssh/vagrant_key" | Out-File -FilePath "$windowsSSH\insecure_private_key" -Encoding ASCII -NoNewline
    
    # Verificar instalación
    $ansibleVersion = wsl -d Ubuntu bash -c "ansible --version 2>/dev/null | head -n1"
    if ($ansibleVersion) {
        Write-Host "      [OK] Ansible instalado: $ansibleVersion" -ForegroundColor Green
    } else {
        Write-Host "      [ERROR] No se pudo instalar Ansible" -ForegroundColor Red
    }
} else {
    Write-Host "      [PENDIENTE] Instala WSL primero" -ForegroundColor Yellow
}

# Configurar VirtualBox Host-Only Network
Write-Host ""
Write-Host "[*] Configurando red Host-Only" -ForegroundColor Yellow
$env:Path += ";C:\Program Files\Oracle\VirtualBox"
try {
    $networks = VBoxManage list hostonlyifs 2>&1
    if ($networks -notmatch "vboxnet") {
        Write-Host "      Creando interfaz vboxnet0..." -ForegroundColor Cyan
        VBoxManage hostonlyif create 2>&1 | Out-Null
        Write-Host "      [OK] Interfaz creada" -ForegroundColor Green
    } else {
        Write-Host "      [OK] Ya configurado" -ForegroundColor Green
    }
} catch {
    Write-Host "      [ADVERTENCIA] No se pudo configurar la red" -ForegroundColor Yellow
}

# Inicializar Terraform
Write-Host ""
Write-Host "[*] Inicializando Terraform" -ForegroundColor Yellow
if (Test-Path "main.tf") {
    Write-Host "      Ejecutando terraform init..." -ForegroundColor Cyan
    terraform init 2>&1 | Out-Null
    if ($?) {
        Write-Host "      [OK] Terraform inicializado" -ForegroundColor Green
    } else {
        Write-Host "      [ERROR] Fallo terraform init" -ForegroundColor Red
    }
} else {
    Write-Host "      [ADVERTENCIA] No se encontro main.tf" -ForegroundColor Yellow
}

# Resumen final
Write-Host ""
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host " INSTALACION COMPLETADA" -ForegroundColor Green
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Requisitos instalados:" -ForegroundColor Yellow
Write-Host "  [$(if (Test-Command 'choco') {'OK'} else {'--'})] Chocolatey" -ForegroundColor $(if (Test-Command 'choco') {'Green'} else {'Red'})
Write-Host "  [$(if (Test-Path 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe') {'OK'} else {'--'})] VirtualBox" -ForegroundColor $(if (Test-Path 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe') {'Green'} else {'Red'})
Write-Host "  [$(if (Test-Command 'terraform') {'OK'} else {'--'})] Terraform" -ForegroundColor $(if (Test-Command 'terraform') {'Green'} else {'Red'})
Write-Host "  [$(if ($wslInstalled) {'OK'} else {'--'})] WSL + Ubuntu" -ForegroundColor $(if ($wslInstalled) {'Green'} else {'Red'})
Write-Host "  [$(if ($ansibleVersion) {'OK'} else {'--'})] Ansible" -ForegroundColor $(if ($ansibleVersion) {'Green'} else {'Red'})
Write-Host ""

if ($wslInstalled -and $ansibleVersion -and (Test-Command 'terraform') -and (Test-Path 'C:\Program Files\Oracle\VirtualBox\VBoxManage.exe')) {
    Write-Host "LISTO PARA USAR!" -ForegroundColor Green
    Write-Host "Ejecuta: .\EJECUTAR-TODO.ps1" -ForegroundColor Cyan
} else {
    Write-Host "Completa las instalaciones pendientes y ejecuta este script de nuevo" -ForegroundColor Yellow
}
Write-Host ""
