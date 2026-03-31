# DevOps VM - Terraform + Ansible

Creación automática de VMs con Terraform y configuración con Ansible.

## Instalación Rápida (Primera Vez)

**Opción 1: Instalación Automática (Recomendado)**
```powershell
# Ejecuta PowerShell como Administrador
.\instalar.ps1
```

Esto instalará automáticamente:
- Chocolatey
- VirtualBox
- Terraform
- WSL + Ubuntu
- Ansible en WSL
- Claves SSH de Vagrant

**Opción 2: Instalación Manual**
1. Instala VirtualBox: https://www.virtualbox.org/wiki/Downloads
2. Instala Terraform: https://www.terraform.io/downloads
3. Instala WSL: `wsl --install -d Ubuntu`
4. Configura Ansible: `.\configurar-wsl.ps1`
5. Inicializa Terraform: `terraform init`

## Uso

```powershell
.\EJECUTAR-TODO.ps1
```

Te preguntará cuántas VMs crear (1 o 2). El script automáticamente:
1. Crea las VMs con Terraform
2. Detecta sus IPs
3. Configura NAT para internet
4. Ejecuta Ansible para instalar nginx y crear usuario
5. Muestra comandos SSH y de gestión

### Crear Más VMs

Ejecuta el script nuevamente. Las nuevas VMs se numerarán automáticamente:
- Primera ejecución: devops-vm-1, devops-vm-2
- Segunda ejecución: devops-vm-3, devops-vm-4
- ...

## Gestión de VMs

### Conexión SSH
```powershell
ssh -i $env:USERPROFILE\.vagrant.d\insecure_private_key vagrant@<IP>
```

### Reconectar VMs sin SSH
Si algunas VMs se crearon pero no respondieron a SSH:
```powershell
.\reconectar-vms.ps1
```

Este script:
- Detecta todas las VMs devops
- Obtiene sus IPs automáticamente
- Configura NAT en las que fallan
- Ejecuta Ansible en las VMs pendientes

### Ver VMs
```powershell
VBoxManage list vms              # Todas las VMs
VBoxManage list runningvms       # VMs en ejecución
```

### Detener/Iniciar VMs
```powershell
VBoxManage controlvm devops-vm-1 poweroff              # Detener
VBoxManage startvm devops-vm-1 --type headless         # Iniciar
```

### Eliminar VMs
```powershell
# Eliminar una VM específica
VBoxManage controlvm devops-vm-1 poweroff
VBoxManage unregistervm devops-vm-1 --delete

# Eliminar TODAS las VMs
terraform destroy -auto-approve
```

## Archivos del Proyecto

- `instalar.ps1` - Instalador automático de requisitos (ejecutar como Admin)
- `EJECUTAR-TODO.ps1` - Script principal (crea y configura todo)
- `reconectar-vms.ps1` - Reconecta y configura VMs que no respondieron a SSH
- `configurar-wsl.ps1` - Setup manual de WSL/Ansible
- `main.tf` - Infraestructura Terraform
- `playbook.yml` - Configuración Ansible
- `inventory.ini` - Auto-generado por el script

## Solución de Problemas

**VMs creadas pero sin SSH/Ansible:**
```powershell
.\reconectar-vms.ps1
```
Este script reconecta automáticamente las VMs que fallaron.

**No se detectan las IPs de las VMs:**
- Espera 5 minutos adicionales
- Ejecuta: `.\reconectar-vms.ps1`

**Error "VBoxManage no se reconoce":**
- Cierra y abre PowerShell
- O ejecuta: `$env:Path += ";C:\Program Files\Oracle\VirtualBox"`

**Terraform muestra timeout pero las VMs funcionan:**
- Es un bug del proveedor terra-farm/virtualbox
- Las VMs se crean correctamente, ignora el error

**Empezar desde cero:**
```powershell
terraform destroy -auto-approve
.\EJECUTAR-TODO.ps1
```
