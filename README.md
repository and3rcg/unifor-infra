# Infraestrutura AWS com Terraform

Este documento explica, em formato de timeline, o passo-a-passo da criação da infraestrutura AWS utilizando Terraform, justificando cada resource e suas configurações.

---

## Timeline de Criação

### Etapa 1: Configuração dos Providers

```hcl
terraform {
  required_providers {
    aws   = { source = "hashicorp/aws", version = "~> 5.0" }
    tls   = { source = "hashicorp/tls", version = "~> 4.0" }
    local = { source = "hashicorp/local", version = "~> 2.0" }
  }
}

provider "aws" {
  region = "us-east-1"
}
```

**Justificativa:**
- **aws**: Provider principal para criar recursos na Amazon Web Services
- **tls**: Necessário para gerar chaves SSH de forma programática (sem depender de arquivos externos)
- **local**: Permite salvar a chave privada SSH localmente para acesso posterior à instância
- **Região us-east-1**: Escolhida por ser a região mais antiga, com maior disponibilidade de serviços e geralmente menor custo

---

### Etapa 2: Criação da VPC (Virtual Private Cloud)

```hcl
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
}
```

**Justificativa:**
- A VPC é o **fundamento de toda a rede** - uma rede virtual isolada dentro da AWS
- **CIDR 10.0.0.0/16**: Fornece 65.536 endereços IP, permitindo expansão futura com múltiplas subnets
- **enable_dns_hostnames**: Permite que instâncias recebam nomes DNS públicos (necessário para acesso via DNS)
- **enable_dns_support**: Habilita resolução DNS dentro da VPC (necessário para comunicação entre serviços)

---

### Etapa 3: Criação do Internet Gateway

```hcl
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
}
```

**Justificativa:**
- O Internet Gateway é a **porta de entrada/saída para a internet**
- Sem ele, os recursos dentro da VPC não conseguem se comunicar com o mundo externo
- É **anexado à VPC** através do `vpc_id`, criando a ponte entre a rede privada e a internet

---

### Etapa 4: Criação da Subnet Pública

```hcl
resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = "us-east-1a"
  map_public_ip_on_launch = true
}
```

**Justificativa:**
- A subnet **segmenta a VPC** em redes menores e mais gerenciáveis
- **CIDR 10.0.1.0/24**: Fornece 256 endereços IP, suficiente para um ambiente de desenvolvimento/teste
- **availability_zone us-east-1a**: Define em qual datacenter físico os recursos serão criados
- **map_public_ip_on_launch**: Atribui automaticamente IP público às instâncias, tornando-as acessíveis pela internet

---

### Etapa 5: Criação da Route Table

```hcl
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
}
```

**Justificativa:**
- A Route Table define **como o tráfego de rede é direcionado**
- **Rota 0.0.0.0/0**: É a rota padrão (default route) - todo tráfego que não corresponde a outras rotas vai para o Internet Gateway
- Isso permite que as instâncias na subnet **acessem a internet** e sejam **acessíveis pela internet**

---

### Etapa 6: Associação da Route Table com a Subnet

```hcl
resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}
```

**Justificativa:**
- **Conecta a subnet à route table**, aplicando as regras de roteamento
- Sem esta associação, a subnet usaria a route table padrão da VPC (que não tem rota para internet)
- Esta associação **transforma a subnet em "pública"** - com acesso direto à internet

---

### Etapa 7: Criação do Security Group

```hcl
resource "aws_security_group" "web_ssh" {
  name        = "web-ssh-sg"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]  # SSH
  }

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]  # HTTP
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]  # Saída livre
  }
}
```

**Justificativa:**
- O Security Group atua como um **firewall virtual** para a instância
- **Porta 22 (SSH)**: Permite acesso remoto para administração do servidor
- **Porta 80 (HTTP)**: Permite tráfego web para servir páginas/aplicações
- **Egress irrestrito**: Permite que a instância acesse qualquer recurso externo (atualizações, downloads, APIs)
- **CIDR 0.0.0.0/0**: Aceita conexões de qualquer IP (em produção, restringiria-se a IPs específicos)

---

### Etapa 8: Data Source para AMI

```hcl
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}
```

**Justificativa:**
- Data source **busca dinamicamente** a AMI mais recente do Amazon Linux 2023
- **most_recent = true**: Garante sempre a versão mais atualizada (com patches de segurança)
- **owners = ["amazon"]**: Filtra apenas AMIs oficiais da Amazon (segurança)
- **Filtro x86_64**: Arquitetura compatível com instâncias t3
- **HVM**: Hardware Virtual Machine - melhor performance que paravirtualização

---

### Etapa 9: Geração da Chave SSH

```hcl
resource "tls_private_key" "ssh_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "aws_key_pair" "deployer" {
  key_name   = "deployer-key"
  public_key = tls_private_key.ssh_key.public_key_openssh
}

resource "local_file" "private_key" {
  content         = tls_private_key.ssh_key.private_key_pem
  filename        = "${path.module}/deployer-key.pem"
  file_permission = "0400"
}
```

**Justificativa:**
- **tls_private_key**: Gera o par de chaves automaticamente, sem necessidade de `ssh-keygen` manual
- **RSA 4096 bits**: Algoritmo robusto e amplamente compatível, com tamanho seguro
- **aws_key_pair**: Registra a chave pública na AWS para injeção nas instâncias
- **local_file**: Salva a chave privada localmente para conexão SSH
- **Permissão 0400**: Apenas leitura pelo dono - exigência do SSH para segurança

---

### Etapa 10: Criação da Instância EC2

```hcl
resource "aws_instance" "web" {
  ami           = data.aws_ami.amazon_linux_2023.id
  instance_type = "t3.micro"
  subnet_id     = aws_subnet.public.id

  vpc_security_group_ids = [aws_security_group.web_ssh.id]
  key_name               = aws_key_pair.deployer.key_name
}
```

**Justificativa:**
- **ami**: Usa a AMI obtida dinamicamente (sempre atualizada)
- **t3.micro**: Instância elegível para Free Tier, ideal para testes/desenvolvimento
- **subnet_id**: Coloca a instância na subnet pública (com IP público e acesso à internet)
- **vpc_security_group_ids**: Aplica as regras de firewall definidas
- **key_name**: Associa a chave SSH para permitir acesso remoto

---

### Etapa 11: Outputs

```hcl
output "instance_public_ip" { value = aws_instance.web.public_ip }
output "instance_public_dns" { value = aws_instance.web.public_dns }
output "ssh_connection_command" {
  value = "ssh -i deployer-key.pem ec2-user@${aws_instance.web.public_ip}"
}
```

**Justificativa:**
- **Outputs facilitam o uso** dos recursos criados
- **IP e DNS públicos**: Informações essenciais para acessar o servidor
- **Comando SSH pronto**: Conveniência para conectar imediatamente após o deploy

---

## Diagrama da Arquitetura

```
┌─────────────────────────────────────────────────────────────┐
│                         INTERNET                            │
└─────────────────────────────┬───────────────────────────────┘
                              │
                    ┌─────────▼─────────┐
                    │  Internet Gateway │
                    └─────────┬─────────┘
                              │
┌─────────────────────────────┼───────────────────────────────┐
│  VPC (10.0.0.0/16)          │                               │
│                             │                               │
│    ┌────────────────────────┼────────────────────────┐      │
│    │  Public Subnet         │       (10.0.1.0/24)    │      │
│    │  (us-east-1a)          │                        │      │
│    │                        │                        │      │
│    │         ┌──────────────▼──────────────┐         │      │
│    │         │       Route Table           │         │      │
│    │         │   0.0.0.0/0 → IGW           │         │      │
│    │         └──────────────┬──────────────┘         │      │
│    │                        │                        │      │
│    │         ┌──────────────▼──────────────┐         │      │
│    │         │      EC2 Instance           │         │      │
│    │         │      (t3.micro)             │         │      │
│    │         │  ┌────────────────────┐     │         │      │
│    │         │  │  Security Group    │     │         │      │
│    │         │  │  - SSH (22)        │     │         │      │
│    │         │  │  - HTTP (80)       │     │         │      │
│    │         │  └────────────────────┘     │         │      │
│    │         └─────────────────────────────┘         │      │
│    │                                                 │      │
│    └─────────────────────────────────────────────────┘      │
│                                                             │
└─────────────────────────────────────────────────────────────┘
```

---

## Guia de Execução do Projeto

Este guia apresenta o passo a passo completo para provisionar a infraestrutura na AWS, configurar o inventário do Ansible e executar o playbook para configurar o servidor web.

### Pré-requisitos

Antes de iniciar, certifique-se de ter instalado:

- **Terraform** (>= 1.0)
- **Ansible** (>= 2.9)
- **AWS CLI** configurado com credenciais válidas (`aws configure`)

```bash
# Verificar instalações
terraform --version
ansible --version
aws sts get-caller-identity
```

---

### Passo 1: Provisionar a Infraestrutura com Terraform

Nesta etapa, o Terraform criará todos os recursos na AWS: VPC, subnet, security group, chave SSH e a instância EC2.

```bash
# 1.1 - Inicializar o Terraform (baixar providers)
terraform init
```

**O que acontece:** O Terraform baixa os providers AWS, TLS e Local necessários para a execução.

```bash
# 1.2 - Visualizar o plano de execução (opcional, mas recomendado)
terraform plan
```

**O que acontece:** Mostra todos os recursos que serão criados, permitindo revisar antes de aplicar.

```bash
# 1.3 - Aplicar a infraestrutura
terraform apply
```

**O que acontece:**
- Cria a VPC, Internet Gateway, Subnet e Route Table
- Configura o Security Group com regras para SSH (22) e HTTP (80)
- Gera o par de chaves SSH e salva a chave privada em `deployer-key.pem`
- Provisiona a instância EC2 com Amazon Linux 2023

**Saída esperada:**
```
Apply complete! Resources: 11 added, 0 changed, 0 destroyed.

Outputs:

instance_id = "i-0abc123def456789"
instance_public_ip = "54.xxx.xxx.xxx"
instance_public_dns = "ec2-54-xxx-xxx-xxx.compute-1.amazonaws.com"
ssh_connection_command = "ssh -i deployer-key.pem ec2-user@54.xxx.xxx.xxx"
private_key_location = "deployer-key.pem (in the same directory as main.tf)"
```

---

### Passo 2: Atualizar o Inventário do Ansible

Após o provisionamento, é necessário atualizar o arquivo `inventory.ini` com o IP público da instância EC2 criada.

```bash
# 2.1 - Executar o script de atualização do inventário
./update-inventory.sh
```

**O que acontece:** O script:
1. Obtém o IP público da instância via `terraform output`
2. Substitui o placeholder `<ENDERECO_IP_EC2>` no arquivo `inventory.ini` pelo IP real

**Saída esperada:**
```
Inventory atualizado com sucesso!
IP da instância EC2: 54.xxx.xxx.xxx
```

**Verificação (opcional):**
```bash
# Conferir o conteúdo do inventory.ini
cat inventory.ini
```

**Resultado esperado:**
```ini
[webservers]
ec2_instance ansible_host=54.xxx.xxx.xxx ansible_user=ec2-user ansible_ssh_private_key_file=./deployer-key.pem ansible_ssh_common_args='-o StrictHostKeyChecking=no'
```

---

### Passo 3: Executar o Playbook Ansible

Com o inventário atualizado, execute o playbook para configurar o servidor web Nginx na instância EC2.

```bash
# 3.1 - Executar o playbook
ansible-playbook -i inventory.ini webserver.yml
```

**O que acontece:** O Ansible conecta via SSH na instância e:
1. Atualiza os pacotes do sistema (`yum update`)
2. Instala o Nginx
3. Inicia e habilita o serviço Nginx
4. Cria uma página HTML personalizada
5. Configura o Nginx para servir na porta 80

**Saída esperada:**
```
PLAY [Configure web server with Nginx] *****************************************

TASK [Gathering Facts] *********************************************************
ok: [ec2_instance]

TASK [Update system packages (yum update)] *************************************
changed: [ec2_instance]

TASK [Install Nginx] ***********************************************************
changed: [ec2_instance]

TASK [Start and enable Nginx service] ******************************************
changed: [ec2_instance]

TASK [Create custom HTML file] *************************************************
changed: [ec2_instance]

...

PLAY RECAP *********************************************************************
ec2_instance               : ok=8    changed=5    unreachable=0    failed=0
```

---

### Passo 4: Verificar o Resultado

Após a execução do playbook, o servidor web estará disponível.

```bash
# 4.1 - Obter o IP/URL do servidor
terraform output instance_public_ip
```

**Acesse no navegador:**
```
http://<IP_PUBLICO>
```

**Ou via terminal:**
```bash
curl http://$(terraform output -raw instance_public_ip)
```

**Resultado esperado:** Uma página HTML estilizada com a mensagem "Server is Live!" e informações sobre o deployment.

---

### Passo 5: Limpeza (Destruir a Infraestrutura)

Quando não precisar mais dos recursos, destrua a infraestrutura para evitar custos.

```bash
# 5.1 - Destruir todos os recursos criados
terraform destroy
```

**O que acontece:** Remove todos os recursos da AWS (EC2, VPC, Security Group, etc.)

---

### Resumo dos Comandos

| Etapa | Comando | Descrição |
|-------|---------|-----------|
| 1 | `terraform init` | Inicializa o Terraform |
| 2 | `terraform apply` | Provisiona a infraestrutura |
| 3 | `./update-inventory.sh` | Atualiza o IP no inventory.ini |
| 4 | `ansible-playbook -i inventory.ini webserver.yml` | Configura o servidor web |
| 5 | `terraform destroy` | Remove a infraestrutura |

---

### Troubleshooting

**Erro: "Permission denied" ao executar o script**
```bash
chmod +x update-inventory.sh
```

**Erro: "Host key verification failed" no Ansible**
O arquivo `inventory.ini` já inclui `-o StrictHostKeyChecking=no` para evitar esse problema.

**Erro: "Connection timed out" no Ansible**
Aguarde alguns segundos após o `terraform apply` para a instância EC2 inicializar completamente.

---

## Ordem de Criação pelo Terraform

O Terraform analisa as dependências e cria os recursos na seguinte ordem:

1. **VPC** (base de tudo)
2. **Internet Gateway** (depende da VPC)
3. **Subnet** (depende da VPC)
4. **Route Table** (depende da VPC e IGW)
5. **Route Table Association** (depende da Subnet e Route Table)
6. **Security Group** (depende da VPC)
7. **TLS Private Key** (independente)
8. **AWS Key Pair** (depende da TLS Key)
9. **Local File** (depende da TLS Key)
10. **Data Source AMI** (independente - consulta)
11. **EC2 Instance** (depende de Subnet, Security Group, Key Pair e AMI)
