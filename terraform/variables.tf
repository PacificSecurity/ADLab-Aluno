variable "subscription_id" { type = string }
variable "resource_group_name" { type = string }
variable "location" { type = string }
variable "dc_size" { type = string }
variable "member_size" { type = string }
variable "vnet_cidr" {
  type    = string
  default = "10.80.1.0/24"
}
variable "os_disk_size_gb" {
  type    = number
  default = 64
}
variable "os_disk_sku" {
  type    = string
  default = "StandardSSD_LRS"
  validation {
    condition     = contains(["StandardSSD_LRS", "Standard_LRS"], var.os_disk_sku)
    error_message = "Use StandardSSD_LRS ou Standard_LRS."
  }
}
