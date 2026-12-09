locals {
  inventory_vms = {
    clickhouse = {
      host        = "clickhouse-0"
      external_ip = module.clickhouse_vm.external_ip_address[0]
      internal_ip = module.clickhouse_vm.internal_ip_address[0]
    }
    vector = {
      host        = "vector-0"
      external_ip = module.vector_vm.external_ip_address[0]
      internal_ip = module.vector_vm.internal_ip_address[0]
    }
    lighthouse = {
      host        = "lighthouse-0"
      external_ip = module.lighthouse_vm.external_ip_address[0]
      internal_ip = module.lighthouse_vm.internal_ip_address[0]
    }
  }
}

resource "local_file" "ansible_inventory" {
  content  = templatefile("${path.module}/templates/inventory.yml.tftpl", { vms = local.inventory_vms, user = var.ansible_user })
  filename = "${path.module}/../playbook/inventory/prod.yml"
}

output "ansible_inventory" {
  value     = local.inventory_vms
  sensitive = false
}
