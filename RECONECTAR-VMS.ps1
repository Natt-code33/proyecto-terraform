# Script para reconectar y configurar VMs que no respondieron
# Uso: .\reconectar-vms.ps1

Clear-Host
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host " Reconexión VMs - Configuración NAT" -ForegroundColor Cyan
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host ""

# PATH de VirtualBox
$env:Path += ";C:\Program Files\Oracle\VirtualBox"

# Detectar todas las VMs devops
Write-Host "[1/4] Detectando VMs..." -ForegroundColor Yellow
$allVMs = VBoxManage list vms 2>$null | Select-String "devops-vm"
$vmNames = @()

if ($allVMs) {
    foreach ($vm in $allVMs) {
        if ($vm -match '"(devops-vm-\d+)"') {
            $vmNames += $matches[1]
        }
    }
}

if ($vmNames.Count -eq 0) {
    Write-Host "No se encontraron VMs devops" -ForegroundColor Red
    exit 1
}

Write-Host "  Encontradas: $($vmNames.Count) VMs" -ForegroundColor Green
foreach ($name in $vmNames) {
    Write-Host "    - $name" -ForegroundColor White
}
Write-Host ""

# Obtener IPs y verificar SSH
Write-Host "[2/4] Obteniendo IPs y verificando SSH..." -ForegroundColor Yellow
$vmData = @()
$vmsPendientes = @()

foreach ($vmName in $vmNames) {
    # Verificar si está en ejecución
    $running = VBoxManage list runningvms 2>$null | Select-String $vmName
    
    if (-not $running) {
        Write-Host "  ${vmName}: [APAGADA] - Iniciando..." -ForegroundColor Yellow
        VBoxManage startvm $vmName --type headless 2>&1 | Out-Null
        Start-Sleep -Seconds 5
    }
    
    # Obtener IP
    $ipOutput = VBoxManage guestproperty enumerate $vmName 2>$null | Select-String "Net/0/V4/IP"
    
    if ($ipOutput -match '(\d+\.\d+\.\d+\.\d+)') {
        $vmIP = $matches[1]
        Write-Host "  $vmName" -ForegroundColor Cyan
        Write-Host "    IP: $vmIP" -ForegroundColor White
        
        # Verificar SSH
        $sshTest = wsl -d Ubuntu bash -c "timeout 3 ssh -i ~/.ssh/vagrant_key -o StrictHostKeyChecking=no -o ConnectTimeout=2 vagrant@$vmIP 'echo OK' 2>/dev/null"
        
        if ($sshTest -eq "OK") {
            Write-Host "    SSH: [OK]" -ForegroundColor Green
            $vmData += @{ name = $vmName; ip = $vmIP; ssh = $true }
        } else {
            Write-Host "    SSH: [SIN RESPUESTA]" -ForegroundColor Red
            $vmsPendientes += @{ name = $vmName; ip = $vmIP }
        }
    } else {
        Write-Host "  ${vmName}: [SIN IP] - VM muy nueva, espera 2 min" -ForegroundColor Yellow
        $vmsPendientes += @{ name = $vmName; ip = $null }
    }
}

Write-Host ""

# Configurar NAT en VMs pendientes
if ($vmsPendientes.Count -gt 0) {
    Write-Host "[3/4] Configurando NAT en VMs pendientes..." -ForegroundColor Yellow
    Write-Host ""
    
    foreach ($vm in $vmsPendientes) {
        if ($vm.ip) {
            Write-Host "  Configurando $($vm.name) ($($vm.ip))..." -ForegroundColor Cyan
            
            # Configurar NAT
            Write-Host "    Activando interfaz enp0s17..." -ForegroundColor DarkGray
            $natResult = wsl -d Ubuntu bash -c "ssh -i ~/.ssh/vagrant_key -o StrictHostKeyChecking=no vagrant@$($vm.ip) 'sudo ip link set enp0s17 up && sudo dhclient enp0s17' 2>&1"
            
            Start-Sleep -Seconds 3
            
            # Verificar SSH de nuevo
            $sshTest = wsl -d Ubuntu bash -c "timeout 3 ssh -i ~/.ssh/vagrant_key -o StrictHostKeyChecking=no -o ConnectTimeout=2 vagrant@$($vm.ip) 'echo OK' 2>/dev/null"
            
            if ($sshTest -eq "OK") {
                Write-Host "    [OK] SSH funcionando" -ForegroundColor Green
                $vmData += @{ name = $vm.name; ip = $vm.ip; ssh = $true }
            } else {
                Write-Host "    [ERROR] SSH sigue sin responder" -ForegroundColor Red
                Write-Host "    Intenta manualmente:" -ForegroundColor Yellow
                Write-Host "      ssh -i $env:USERPROFILE\.vagrant.d\insecure_private_key vagrant@$($vm.ip)" -ForegroundColor DarkGray
            }
        } else {
            Write-Host "  $($vm.name): Esperando IP..." -ForegroundColor Yellow
            Write-Host "    Ejecuta: VBoxManage guestproperty enumerate $($vm.name) | Select-String 'IP'" -ForegroundColor DarkGray
        }
        Write-Host ""
    }
} else {
    Write-Host "[3/4] Todas las VMs tienen SSH funcionando" -ForegroundColor Green
    Write-Host ""
}

# Configurar con Ansible
if ($vmData.Count -gt 0) {
    Write-Host "[4/4] Configurando VMs con Ansible..." -ForegroundColor Yellow
    
    # Generar inventory
    $inventoryContent = "[devops]`n"
    foreach ($vm in $vmData) {
        if ($vm.ssh) {
            $inventoryContent += "$($vm.ip) ansible_user=vagrant ansible_ssh_private_key_file=~/.ssh/vagrant_key ansible_become_pass=vagrant`n"
        }
    }
    $inventoryContent += "`n[devops:vars]`nansible_ssh_common_args='-o StrictHostKeyChecking=no'`n"
    Set-Content -Path "inventory.ini" -Value $inventoryContent -NoNewline
    
    Write-Host "  Ejecutando playbook en $($vmData.Count) VM(s)..." -ForegroundColor Cyan
    Write-Host ""
    
    # Ejecutar Ansible con output visible
    wsl -d Ubuntu ansible-playbook -i inventory.ini playbook.yml
    
    if ($LASTEXITCODE -eq 0) {
        Write-Host ""
        Write-Host "=====================================" -ForegroundColor Cyan
        Write-Host " CONFIGURACION COMPLETADA" -ForegroundColor Green
        Write-Host "=====================================" -ForegroundColor Cyan
        Write-Host ""
        
        foreach ($vm in $vmData) {
            if ($vm.ssh) {
                Write-Host "$($vm.name)" -ForegroundColor Cyan
                Write-Host "  IP: $($vm.ip)" -ForegroundColor White
                $keyPath = "$env:USERPROFILE\.vagrant.d\insecure_private_key"
                Write-Host "  SSH: ssh -i $keyPath vagrant@$($vm.ip)" -ForegroundColor DarkGray
                Write-Host ""
            }
        }
    } else {
        Write-Host ""
        Write-Host "Algunas tareas de Ansible fallaron" -ForegroundColor Yellow
        Write-Host "Revisa el output de arriba para detalles" -ForegroundColor Yellow
    }
} else {
    Write-Host "[4/4] No hay VMs listas para configurar" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Posibles causas:" -ForegroundColor Yellow
    Write-Host "  - VMs muy nuevas (espera 2-3 min y ejecuta de nuevo)" -ForegroundColor White
    Write-Host "  - Problemas de red en las VMs" -ForegroundColor White
    Write-Host "  - VMs apagadas" -ForegroundColor White
}

Write-Host ""
