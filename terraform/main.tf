data "azurerm_resource_group" "lab" {
  name = var.resource_group_name
}

locals {
  hosts_subnet_cidr = cidrsubnet(var.vnet_cidr, 3, 0)
  dc_private_ip     = cidrhost(local.hosts_subnet_cidr, 4)
  member_private_ip = cidrhost(local.hosts_subnet_cidr, 6)
  tags = {
    project = "ad-lab-aluno"
    owner   = "student"
  }
  vms = {
    dc     = { size = var.dc_size, computer_name = "DC01", private_ip = local.dc_private_ip }
    member = { size = var.member_size, computer_name = "WS01", private_ip = local.member_private_ip }
  }
}

resource "azurerm_virtual_network" "lab" {
  name                = "vnet-adlab-pratica"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = var.location
  address_space       = [var.vnet_cidr]
  dns_servers         = [local.dc_private_ip]
  tags                = local.tags
}

resource "azurerm_subnet" "hosts" {
  name                            = "snet-hosts"
  resource_group_name             = data.azurerm_resource_group.lab.name
  virtual_network_name            = azurerm_virtual_network.lab.name
  address_prefixes                = [local.hosts_subnet_cidr]
  default_outbound_access_enabled = false
  service_endpoints               = ["Microsoft.Storage"]
}

resource "azurerm_network_security_group" "hosts" {
  name                = "nsg-adlab-pratica"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = var.location
  tags                = local.tags
}

# A regra Allow-RDP-Student (prioridade 100) é gerenciada por access.py.
# Sem ela, a Internet não alcança as VMs. Não edite a regra manualmente no portal.
resource "azurerm_network_security_rule" "deny_internal_management" {
  name                        = "Deny-Internal-Management"
  resource_group_name         = data.azurerm_resource_group.lab.name
  network_security_group_name = azurerm_network_security_group.hosts.name
  priority                    = 110
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_ranges     = ["3389", "5985", "5986"]
  source_address_prefix       = local.hosts_subnet_cidr
  destination_address_prefix  = local.dc_private_ip
}

resource "azurerm_network_security_rule" "deny_internet_inbound" {
  name                        = "Deny-Internet-Inbound"
  resource_group_name         = data.azurerm_resource_group.lab.name
  network_security_group_name = azurerm_network_security_group.hosts.name
  priority                    = 120
  direction                   = "Inbound"
  access                      = "Deny"
  protocol                    = "*"
  source_port_range           = "*"
  destination_port_range      = "*"
  source_address_prefix       = "Internet"
  destination_address_prefix  = local.hosts_subnet_cidr
}

resource "azurerm_subnet_network_security_group_association" "hosts" {
  subnet_id                 = azurerm_subnet.hosts.id
  network_security_group_id = azurerm_network_security_group.hosts.id
}

resource "azurerm_public_ip" "member" {
  name                = "pip-adlab-pratica-member"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = var.location
  allocation_method   = "Static"
  sku                 = "Standard"
  ip_version          = "IPv4"
  tags                = local.tags
}

resource "azurerm_network_interface" "vm" {
  for_each            = local.vms
  name                = "nic-adlab-pratica-${each.key}"
  resource_group_name = data.azurerm_resource_group.lab.name
  location            = var.location
  dns_servers         = ["168.63.129.16"]
  tags                = local.tags

  ip_configuration {
    name                          = "ipconfig1"
    subnet_id                     = azurerm_subnet.hosts.id
    private_ip_address_allocation = "Static"
    private_ip_address            = each.value.private_ip
    public_ip_address_id          = each.key == "member" ? azurerm_public_ip.member.id : null
  }
}

resource "random_password" "local_admin" {
  for_each         = local.vms
  length           = 24
  min_lower        = 2
  min_upper        = 2
  min_numeric      = 2
  min_special      = 2
  override_special = "!#$%*-_=+?"
}

resource "azurerm_windows_virtual_machine" "vm" {
  for_each              = local.vms
  name                  = "vm-adlab-pratica-${each.key}"
  resource_group_name   = data.azurerm_resource_group.lab.name
  location              = var.location
  size                  = each.value.size
  computer_name         = each.value.computer_name
  admin_username        = "labadmin"
  admin_password        = random_password.local_admin[each.key].result
  network_interface_ids = [azurerm_network_interface.vm[each.key].id]
  provision_vm_agent    = true
  tags                  = local.tags

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = var.os_disk_sku
    disk_size_gb         = var.os_disk_size_gb
  }

  source_image_reference {
    publisher = "MicrosoftWindowsServer"
    offer     = "WindowsServer"
    sku       = "2022-datacenter-azure-edition-smalldisk"
    version   = "latest"
  }
}

# Storage privado, temporário ao lab, para enviar os scripts ao DC sem IP público.
resource "azurerm_storage_account" "provisioning" {
  name                            = "stlab${substr(md5("${var.subscription_id}-${var.resource_group_name}"), 0, 18)}"
  resource_group_name             = data.azurerm_resource_group.lab.name
  location                        = var.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  https_traffic_only_enabled      = true
  allow_nested_items_to_be_public = false
  tags                            = local.tags
}

resource "azurerm_storage_container" "provisioning" {
  name                  = "provisioning"
  storage_account_id    = azurerm_storage_account.provisioning.id
  container_access_type = "private"
}
