#!/bin/bash

# Script para atualizar o inventory.ini com o IP da instância EC2

INVENTORY_FILE="inventory.ini"
PLACEHOLDER="<ENDERECO_IP_EC2>"

# Obtém o IP público da instância EC2 do output do Terraform
EC2_IP=$(terraform output -raw instance_public_ip 2>/dev/null)

# Verifica se o comando foi executado com sucesso
if [ $? -ne 0 ] || [ -z "$EC2_IP" ]; then
    echo "Erro: Não foi possível obter o IP da instância EC2."
    echo "Verifique se o Terraform foi aplicado corretamente (terraform apply)."
    exit 1
fi

# Verifica se o arquivo inventory.ini existe
if [ ! -f "$INVENTORY_FILE" ]; then
    echo "Erro: Arquivo $INVENTORY_FILE não encontrado."
    exit 1
fi

# Substitui o placeholder pelo IP real
sed -i "s/$PLACEHOLDER/$EC2_IP/g" "$INVENTORY_FILE"

echo "Inventory atualizado com sucesso!"
echo "IP da instância EC2: $EC2_IP"
