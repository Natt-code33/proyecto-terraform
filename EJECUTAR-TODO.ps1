# Creación y configuración automática de VMs con Terraform + Ansible
# Uso: .\EJECUTAR-TODO.ps1

Clear-Host
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host " DevOps VM - Setup Automático" -ForegroundColor Cyan
Write-Host "=====================================" -ForegroundColor Cyan
Write-Host ""

# PATH de VirtualBox
$env:Path += ";C:\Program Files\Oracle\VirtualBox"

# Detectar VMs existentes
$existingVMs = VBoxManage list vms 2>$null | Select-String "devops-vm"
$vmNumbers = @()
if ($existingVMs) {
    foreach ($vm in $existingVMs) {
        if ($vm -match 'devops-vm-(\d+)') {
            $vmNumbers += [int]$matches[1]
        }
    }
}
$nextIndex = if ($vmNumbers.Count -gt 0) { ($vmNumbers | Measure-Object -Maximum).Maximum + 1 } else { 1 }

if ($vmNumbers.Count -gt 0) {
    Write-Host "VMs existentes: $($vmNumbers.Count)" -ForegroundColor Yellow
    Write-Host "Nueva numeración desde: devops-vm-$nextIndex" -ForegroundColor Cyan
    Write-Host ""
}

# Preguntar cantidad
Write-Host "¿Cuántas VMs crear? [1-2]" -ForegroundColor Yellow
$vmCount = Read-Host -Prompt "Cantidad"
if ([string]::IsNullOrWhiteSpace($vmCount)) { $vmCount = 1 }
$vmCount = [int]$vmCount

if ($vmCount -lt 1 -or $vmCount -gt 2) {
    Write-Host "ERROR: Solo 1 o 2 VMs por ejecución" -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "[1/3] Creando $vmCount VM(s)..." -ForegroundColor Yellow

# Crear VMs con Terraform
Write-Host "      Ejecutando terraform apply..." -ForegroundColor DarkGray
Write-Host ""

# Ejecutar Terraform en background con indicador de progreso
$terraformJob = Start-Job -ScriptBlock {
    param($vmCount, $nextIndex)
    Set-Location $using:PWD
    terraform apply -auto-approve -var="vm_count=$vmCount" -var="vm_start_index=$nextIndex" 2>&1
} -ArgumentList $vmCount, $nextIndex

# Mostrar barra de progreso mientras Terraform trabaja
$spinner = @('⠋', '⠙', '⠹', '⠸', '⠼', '⠴', '⠦', '⠧', '⠇', '⠏')
$spinnerIndex = 0
$elapsedSeconds = 0

Write-Host "      Progreso: " -NoNewline -ForegroundColor Cyan

while ($terraformJob.State -eq 'Running') {
    $spinnerIndex = ($spinnerIndex + 1) % 10
    $elapsed = [math]::Floor($elapsedSeconds)
    
    # Barra de progreso con spinner
    Write-Host "`r      Progreso: $($spinner[$spinnerIndex]) [${elapsed}s] " -NoNewline -ForegroundColor Cyan
    
    # Mensaje contextual según el tiempo
    if ($elapsedSeconds -lt 10) {
        Write-Host "Inicializando proveedor...  " -NoNewline -ForegroundColor DarkGray
    } elseif ($elapsedSeconds -lt 30) {
        Write-Host "Creando VMs en VirtualBox..." -NoNewline -ForegroundColor DarkGray
    } elseif ($elapsedSeconds -lt 60) {
        Write-Host "Configurando red...         " -NoNewline -ForegroundColor DarkGray
    } elseif ($elapsedSeconds -lt 120) {
        Write-Host "Iniciando VMs...            " -NoNewline -ForegroundColor DarkGray
    } else {
        Write-Host "Finalizando...              " -NoNewline -ForegroundColor DarkGray
    }
    
    Start-Sleep -Milliseconds 300
    $elapsedSeconds += 0.3
}

Write-Host "`r      Progreso: [OK] [${elapsed}s] Terraform completado!                                    " -ForegroundColor Green
Write-Host ""

# Obtener resultado
$terraformOutput = Receive-Job -Job $terraformJob
Remove-Job -Job $terraformJob

# Verificar VMs creadas con reintentos
Write-Host "      Verificando creacion..." -ForegroundColor DarkGray
$maxWait = 30
$waited = 0
$vmList = @()

while ($waited -lt $maxWait) {
    Start-Sleep -Seconds 5
    $waited += 5
    
    $vms = VBoxManage list runningvms 2>$null
    $vmList = @()
    
    for ($i = 0; $i -lt $vmCount; $i++) {
        $vmName = "devops-vm-$($nextIndex + $i)"
        if ($vms -match $vmName) {
            $vmList += $vmName
        }
    }
    
    if ($vmList.Count -eq $vmCount) {
        break
    }
    
    if ($waited -lt $maxWait) {
        Write-Host "      Esperando... ($($vmList.Count)/$vmCount VMs detectadas)" -ForegroundColor DarkGray
    }
}

if ($vmList.Count -eq 0) {
    Write-Host "ERROR: No se crearon VMs" -ForegroundColor Red
    exit 1
}

if ($vmList.Count -lt $vmCount) {
    Write-Host "  [ADVERTENCIA] Solo se crearon $($vmList.Count) de $vmCount VMs" -ForegroundColor Yellow
    Write-Host "      Bug conocido del proveedor terraform" -ForegroundColor DarkGray
    Write-Host "      Ejecuta el script de nuevo para crear las faltantes" -ForegroundColor Yellow
} else {
    Write-Host "  [OK] $($vmList.Count) VM(s) creadas" -ForegroundColor Green
}

# Esperar que SSH esté listo
Write-Host ""
Write-Host '[2/3] Esperando inicio de VMs (120 seg)...' -ForegroundColor Yellow
Start-Sleep -Seconds 120

# Detectar IPs con SSH activo
Write-Host "      Detectando IPs..." -ForegroundColor Cyan
$vmData = @()

# Método 1: Obtener IPs directamente de VBoxManage (más rápido y confiable)
Write-Host "      Consultando VBoxManage por IPs..." -ForegroundColor DarkGray
foreach ($vmName in $vmList) {
    $ipOutput = VBoxManage guestproperty enumerate $vmName 2>$null | Select-String "Net/0/V4/IP"
    if ($ipOutput -match '(\d+\.\d+\.\d+\.\d+)') {
        $vmIP = $matches[1]
        Write-Host "      -> $vmName detectada: $vmIP" -ForegroundColor Green
        
        # Verificar SSH y configurar NAT
        $sshTest = wsl -d Ubuntu bash -c "timeout 3 ssh -i ~/.ssh/vagrant_key -o StrictHostKeyChecking=no -o ConnectTimeout=2 vagrant@$vmIP 'echo OK' 2>/dev/null"
        if ($sshTest -eq "OK") {
            $vmData += @{ name = $vmName; ip = $vmIP }
            Write-Host "      -> Configurando NAT..." -ForegroundColor DarkGray
            wsl -d Ubuntu bash -c "ssh -i ~/.ssh/vagrant_key -o StrictHostKeyChecking=no vagrant@$vmIP 'sudo ip link set enp0s17 up && sudo dhclient enp0s17'" 2>&1 | Out-Null
        } else {
            Write-Host "      -> SSH no responde aun en $vmIP" -ForegroundColor Yellow
        }
    }
}

# Método 2: Escaneo SSH si faltan VMs (fallback)
if ($vmData.Count -lt $vmList.Count) {
    Write-Host "      Escaneando red 192.168.56.101-120..." -ForegroundColor DarkGray
    $maxRetries = 3
    
    for ($retry = 1; $retry -le $maxRetries; $retry++) {
        if ($retry -gt 1) {
            Write-Host "      Reintento $retry/$maxRetries (esperando 45 seg)..." -ForegroundColor Yellow
            Start-Sleep -Seconds 45
        }
        
        foreach ($ip in 101..120) {
            $testIP = "192.168.56.$ip"
            $result = wsl -d Ubuntu bash -c "timeout 2 ssh -i ~/.ssh/vagrant_key -o StrictHostKeyChecking=no -o ConnectTimeout=1 vagrant@$testIP 'echo OK' 2>/dev/null"
            
            if ($result -eq "OK") {
                # Verificar si ya tenemos esta IP
                $exists = $false
                foreach ($existing in $vmData) {
                    if ($existing.ip -eq $testIP) { $exists = $true; break }
                }
                
                if (-not $exists) {
                    # Asignar VM pendiente
                    $foundVM = $null
                    foreach ($vm in $vmList) {
                        $alreadyAssigned = $false
                        foreach ($data in $vmData) {
                            if ($data.name -eq $vm) { $alreadyAssigned = $true; break }
                        }
                        if (-not $alreadyAssigned) {
                            $foundVM = $vm
                            break
                        }
                    }
                    
                    if ($foundVM) {
                        $vmData += @{ name = $foundVM; ip = $testIP }
                        Write-Host "      -> Encontrada: $foundVM en $testIP" -ForegroundColor Green
                        
                        # Configurar NAT
                        Write-Host "      -> Configurando NAT..." -ForegroundColor DarkGray
                        wsl -d Ubuntu bash -c "ssh -i ~/.ssh/vagrant_key -o StrictHostKeyChecking=no vagrant@$testIP 'sudo ip link set enp0s17 up && sudo dhclient enp0s17'" 2>&1 | Out-Null
                    }
                }
                
                if ($vmData.Count -eq $vmList.Count) { break }
            }
        }
        
        if ($vmData.Count -eq $vmList.Count) { break }
    }
}

if ($vmData.Count -eq 0) {
    Write-Host "ERROR: No se detectó SSH en las VMs" -ForegroundColor Red
    Write-Host "Espera 5 min y ejecuta nuevamente" -ForegroundColor Yellow
    exit 1
}

if ($vmData.Count -lt $vmList.Count) {
    Write-Host "  [ADVERTENCIA] Solo se detectaron $($vmData.Count) de $($vmList.Count) VMs con SSH" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "      VMs creadas pero sin SSH detectado:" -ForegroundColor Yellow
    foreach ($vm in $vmList) {
        $found = $false
        foreach ($data in $vmData) {
            if ($data.name -eq $vm) { $found = $true; break }
        }
        if (-not $found) {
            Write-Host "      - $vm" -ForegroundColor Red
            Write-Host "        Obtener IP: VBoxManage guestproperty enumerate $vm | Select-String 'IP'" -ForegroundColor DarkGray
        }
    }
    Write-Host ""
    Write-Host "      Continuando con las VMs detectadas..." -ForegroundColor Cyan
    Write-Host ""
} else {
    Write-Host "  [OK] $($vmData.Count) VM(s) con SSH listo" -ForegroundColor Green
}

# Generar inventory para Ansible
$inventoryContent = "[devops]`n"
foreach ($vm in $vmData) {
    $inventoryContent += "$($vm.ip) ansible_user=vagrant ansible_ssh_private_key_file=~/.ssh/vagrant_key ansible_become_pass=vagrant`n"
}
$inventoryContent += "`n[devops:vars]`nansible_ssh_common_args='-o StrictHostKeyChecking=no'`n"
Set-Content -Path "inventory.ini" -Value $inventoryContent -NoNewline
Write-Host "      Inventory creado con $($vmData.Count) host(s)" -ForegroundColor DarkGray

# Configurar con Ansible
Write-Host ""
Write-Host "[3/3] Configurando VMs con Ansible..." -ForegroundColor Yellow
Write-Host "      Creando usuario, instalando nginx..." -ForegroundColor DarkGray
Write-Host ""

# Ejecutar Ansible en background con indicador de progreso
$ansibleJob = Start-Job -ScriptBlock {
    param($inventoryPath, $playbookPath)
    Set-Location $using:PWD
    wsl -d Ubuntu ansible-playbook -i $inventoryPath -v $playbookPath 2>&1
} -ArgumentList "inventory.ini", "playbook.yml"

# Mostrar barra de progreso mientras Ansible trabaja
$spinner = @('|', '/', '-', '\')
$spinnerIndex = 0
$elapsedSeconds = 0

Write-Host "      Progreso: " -NoNewline -ForegroundColor Cyan

while ($ansibleJob.State -eq 'Running') {
    $spinnerIndex = ($spinnerIndex + 1) % 4
    $elapsed = [math]::Floor($elapsedSeconds)
    
    # Barra de progreso con spinner
    Write-Host "`r      Progreso: $($spinner[$spinnerIndex]) [${elapsed}s] " -NoNewline -ForegroundColor Cyan
    
    # Mensaje contextual según el tiempo
    if ($elapsedSeconds -lt 15) {
        Write-Host "Conectando a VMs...         " -NoNewline -ForegroundColor DarkGray
    } elseif ($elapsedSeconds -lt 35) {
        Write-Host "Creando usuario devopsuser..." -NoNewline -ForegroundColor DarkGray
    } elseif ($elapsedSeconds -lt 60) {
        Write-Host "Instalando nginx...        " -NoNewline -ForegroundColor DarkGray
    } else {
        Write-Host "Finalizando configuracion..." -NoNewline -ForegroundColor DarkGray
    }
    
    Start-Sleep -Milliseconds 250
    $elapsedSeconds += 0.25
}

Write-Host "`r      Progreso: [OK] [${elapsed}s] Completado!                                    " -ForegroundColor Green
Write-Host ""

# Obtener resultado
$ansibleOutput = Receive-Job -Job $ansibleJob
if ($ansibleJob.State -eq 'Completed') {
    $ansibleExitCode = 0
} else {
    $ansibleExitCode = 1
}
Remove-Job -Job $ansibleJob

if ($ansibleExitCode -eq 0 -and $ansibleOutput -notmatch "failed=") {
    Write-Host '  [OK] Configuracion completada' -ForegroundColor Green
    Write-Host ''
    Write-Host '=====================================' -ForegroundColor Cyan
    Write-Host ' COMPLETADO' -ForegroundColor Green
    Write-Host '=====================================' -ForegroundColor Cyan
    Write-Host ''
    
    foreach ($vm in $vmData) {
        Write-Host "$($vm.name)" -ForegroundColor Cyan
        Write-Host "  IP: $($vm.ip)" -ForegroundColor White
        $keyPath = "$env:USERPROFILE\.vagrant.d\insecure_private_key"
        Write-Host "  SSH: ssh -i $keyPath vagrant@$($vm.ip)" -ForegroundColor DarkGray
        Write-Host ''
    }
    
    Write-Host '=====================================' -ForegroundColor Cyan
    Write-Host ' COMANDOS UTILES' -ForegroundColor Yellow
    Write-Host '=====================================' -ForegroundColor Cyan
    Write-Host ''
    Write-Host 'Dentro de las VMs (via SSH):' -ForegroundColor Yellow
    Write-Host '  cat /home/devopsuser/proyecto_devops/bienvenida.txt' -ForegroundColor White
    Write-Host '  systemctl status nginx' -ForegroundColor White
    Write-Host '  curl localhost' -ForegroundColor White
    Write-Host ''
    
    Write-Host 'Gestionar VMs:' -ForegroundColor Yellow
    Write-Host '  Ver VMs en ejecucion:' -ForegroundColor White
    Write-Host '    VBoxManage list runningvms' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '  Detener una VM:' -ForegroundColor White
    Write-Host '    VBoxManage controlvm devops-vm-1 poweroff' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '  Iniciar una VM:' -ForegroundColor White
    Write-Host '    VBoxManage startvm devops-vm-1 --type headless' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '  Eliminar una VM especifica:' -ForegroundColor White
    Write-Host '    VBoxManage controlvm devops-vm-1 poweroff' -ForegroundColor DarkGray
    Write-Host '    VBoxManage unregistervm devops-vm-1 --delete' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '  ELIMINAR TODAS LAS VMs:' -ForegroundColor Red
    Write-Host '    terraform destroy -auto-approve' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '  Ver estado completo:' -ForegroundColor White
    Write-Host '    VBoxManage list vms' -ForegroundColor DarkGray
    Write-Host '    VBoxManage showvminfo devops-vm-1' -ForegroundColor DarkGray
    Write-Host ''
    Write-Host '  Reconectar y configurar VMs sin SSH:' -ForegroundColor White
    Write-Host '    .\reconectar-vms.ps1' -ForegroundColor Cyan
    Write-Host ''
    
    # Advertencia si hay VMs sin SSH detectado
    if ($vmData.Count -lt $vmList.Count) {
        Write-Host '=====================================' -ForegroundColor Yellow
        Write-Host " VMs SIN CONFIGURAR" -ForegroundColor Yellow
        Write-Host '=====================================' -ForegroundColor Yellow
        Write-Host ''
        Write-Host "Las siguientes VMs se crearon pero NO respondieron a SSH:" -ForegroundColor White
        Write-Host ''
        
        foreach ($vm in $vmList) {
            $found = $false
            foreach ($data in $vmData) {
                if ($data.name -eq $vm) { $found = $true; break }
            }
            if (-not $found) {
                Write-Host "  $vm" -ForegroundColor Red
                Write-Host "    1. Obtener IP:" -ForegroundColor Yellow
                Write-Host "       VBoxManage guestproperty enumerate $vm | Select-String 'IP'" -ForegroundColor DarkGray
                Write-Host ''
                Write-Host "    2. Conectar por SSH (reemplaza <IP>):" -ForegroundColor Yellow
                Write-Host "       ssh -i $env:USERPROFILE\.vagrant.d\insecure_private_key vagrant@<IP>" -ForegroundColor DarkGray
                Write-Host ''
                Write-Host "    3. Configurar NAT manualmente:" -ForegroundColor Yellow
                Write-Host "       sudo ip link set enp0s17 up && sudo dhclient enp0s17" -ForegroundColor DarkGray
                Write-Host ''
            }
        }
        
        Write-Host "Nota: Estas VMs existen pero Ansible no pudo configurarlas" -ForegroundColor DarkGray
        Write-Host "      Puedes configurarlas manualmente con los comandos de arriba" -ForegroundColor DarkGray
        Write-Host ''
    }
    
    # Advertencia si faltaron VMs en la creacion
    if ($vmList.Count -lt $vmCount) {
        Write-Host '=====================================' -ForegroundColor Yellow
        Write-Host " ATENCION: Faltaron VMs en Creacion" -ForegroundColor Yellow
        Write-Host '=====================================' -ForegroundColor Yellow
        Write-Host ''
        Write-Host "Se solicitaron: $vmCount VMs" -ForegroundColor White
        Write-Host "Se crearon: $($vmList.Count) VMs" -ForegroundColor White
        Write-Host ''
        Write-Host 'Para crear las VMs faltantes:' -ForegroundColor Yellow
        Write-Host '  .\EJECUTAR-TODO.ps1' -ForegroundColor Cyan
        Write-Host ''
        Write-Host 'Nota: Es un bug conocido del proveedor terraform' -ForegroundColor DarkGray
        Write-Host '      Las nuevas VMs se numeraran automaticamente' -ForegroundColor DarkGray
        Write-Host ''
    }
} else {
    Write-Host 'ERROR: Ansible falló' -ForegroundColor Red
    Write-Host 'Revisa la conectividad SSH' -ForegroundColor Yellow
    exit 1
}
