terraform {
  required_providers {
    virtualbox = {
      source  = "terra-farm/virtualbox"
      version = "0.2.2-alpha.1"
    }
  }
}

provider "virtualbox" {}

# Variable: Numero de VMs a crear (por defecto 1, máximo 2 por ejecución)
variable "vm_count" {
  description = "Numero de VMs a crear en esta ejecución (máximo 2)"
  type        = number
  default     = 1
  
  validation {
    condition     = var.vm_count >= 1 && var.vm_count <= 2
    error_message = "El número de VMs debe estar entre 1 y 2 por ejecución."
  }
}

# Variable: Número base para nomenclatura secuencial
variable "vm_start_index" {
  description = "Índice inicial para nombrar VMs (permite numeración secuencial)"
  type        = number
  default     = 1
}

# Ejercicio 1: Crear VM(s) con Terraform (numeración secuencial automática)
resource "virtualbox_vm" "devops_vm" {
  count  = var.vm_count
  name   = "devops-vm-${var.vm_start_index + count.index}"
  image  = "https://app.vagrantup.com/ubuntu/boxes/focal64/versions/20211026.0.0/providers/virtualbox.box"
  cpus   = 2
  memory = "2048 mib"

  # Adaptador NAT para acceso a Internet y SSH via port forwarding
  network_adapter {
    type = "nat"
  }

  # Red host-only para acceso directo desde el host
  network_adapter {
    type           = "hostonly"
    host_interface = "VirtualBox Host-Only Ethernet Adapter"
  }
}

# Outputs para ejercicio 2 (SSH)
output "vm_names" {
  value       = [for vm in virtualbox_vm.devops_vm : vm.name]
  description = "Nombres de las VMs creadas"
}

output "vm_ips" {
  value       = [for vm in virtualbox_vm.devops_vm : vm.network_adapter[1].ipv4_address]
  description = "IPs de las VMs (usar para SSH y Ansible)"
}

output "vm_count" {
  value       = length(virtualbox_vm.devops_vm)
  description = "Cantidad de VMs creadas"
}

output "ssh_connections" {
  value       = [for vm in virtualbox_vm.devops_vm : "ssh -i '$${env:USERPROFILE}\\.vagrant.d\\insecure_private_key' vagrant@${vm.network_adapter[1].ipv4_address}"]
  description = "Comandos para conectar por SSH a cada VM"
}

output "ansible_inventory" {
  value       = join("\n", [for vm in virtualbox_vm.devops_vm : "${vm.network_adapter[1].ipv4_address} ansible_user=vagrant ansible_ssh_private_key_file=~/.ssh/vagrant_key"])
  description = "Hosts para inventory.ini de Ansible"
}