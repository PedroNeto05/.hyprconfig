# Instalação do Ambiente

**⚠️ Aviso Importante: Esta configuração foi desenvolvida e funciona exclusivamente no Arch Linux.**

Siga as instruções abaixo para configurar tudo corretamente.

## Instalação Principal

Primeiro, clone este repositório para a sua máquina:

```bash
git clone https://github.com/PedroNeto05/.hyprconfig
cd .hyprconfig
```

Após clonar o repositório, execute o script de pré-instalação para preparar o sistema e, em seguida, rode a instalação principal:

```bash
./pre.sh
./install.sh
```

### Seleção de CPU e GPU

Por padrão, o `install.sh` **detecta automaticamente** o fabricante da CPU e da GPU e
instala o microcode e os drivers corretos (AMD, Intel ou NVIDIA). A detecção funciona
inclusive em máquinas mistas (ex.: CPU AMD + GPU NVIDIA).

Caso a detecção falhe ou você queira forçar manualmente, use as flags `--cpu` e `--gpu`:

```bash
./install.sh --cpu amd --gpu nvidia
```

| Flag    | Valores aceitos          |
| ------- | ------------------------ |
| `--cpu` | `amd`, `intel`           |
| `--gpu` | `amd`, `intel`, `nvidia` |

> As flags podem ser combinadas com as demais (`--plymouth`, `--gaming`). Rode
> `./install.sh --help` para ver todas as opções.

A detecção lê os IDs PCI das placas de vídeo direto do `/sys` (não depende do texto do
`lspci`). Para **NVIDIA**, o driver é escolhido pela geração da placa:

| Placa | Pacote |
| --- | --- |
| Turing em diante (GTX 16xx, RTX 20xx/30xx/40xx/50xx) | `nvidia-open-dkms` (repositório oficial) |
| Maxwell / Pascal / Volta (GTX 9xx/10xx, MX1xx–3xx) | `nvidia-580xx-dkms` (AUR) — o driver 590+ não suporta mais |

> O antigo `nvidia-dkms` não existe mais no Arch; tê-lo na lista abortava a instalação inteira.

Com **NVIDIA**, veja também [Configuração da GPU NVIDIA](#configuração-da-gpu-nvidia-hyprland)
e, em notebook com duas GPUs, [GPU híbrida](#gpu-híbrida-notebook-com-intelamd--nvidia).

### Detecção de notebook

O `install.sh` também detecta se a máquina é um **notebook** (bateria em
`/sys/class/power_supply/BAT*`, chassi do `hostnamectl` ou `chassis_type` do DMI). Não
há flag para isso — o mesmo repositório serve desktop e notebook.

**Em notebook são adicionados:**

| Pacote | Para quê |
| --- | --- |
| `power-mode` (script do repo) | modos Econômico / Equilibrado / Desempenho / Turbo (menu na waybar, `SUPER+SHIFT+P`) — ver [Modos de energia](#modos-de-energia) |
| `brightnessctl` | brilho da tela e do teclado (também instalado em desktop, pois o keybind existe sempre) |
| `upower` | leitura de bateria e desligamento automático em carga crítica |
| `powertop`, `acpi` | diagnóstico de consumo |
| `iio-sensor-proxy` | acelerômetro / sensor de luz (2-em-1 e conversíveis) |
| `thermald` | apenas em CPU **Intel** — gerenciamento térmico |
| `switcheroo-control` | apenas em **GPU híbrida** (iGPU + dGPU) |
| `nvidia-prime` | apenas em **GPU híbrida com NVIDIA** — `prime-run <app>` abre o app na dGPU |

**Em notebook são omitidos:**

- `corectrl` e `radeontop` — ferramentas de overclock/undervolt de GPU AMD **dedicada**.
  Em GPU mobile os controles vêm bloqueados no firmware, então só são instalados em
  desktop com GPU AMD. O autostart do CoreCtrl também passou a ser condicional.
- `gamescope-session-cachyos` (no modo `--gaming`) — a sessão "modo console" é feita
  para TV/desktop. O binário `gamescope` continua sendo instalado normalmente.

**Configurações aplicadas automaticamente em notebook:**

- **Monitor externo:** conectar um monitor externo **não mexe no painel interno** — os
  dois ficam ligados lado a lado. A única coisa que desliga o painel interno é fechar a
  tampa.
- **Tampa (lid switch):** o que acontece ao fechar depende de haver monitor externo:

  | Ao fechar a tampa | Painel interno | Máquina |
  | --- | --- | --- |
  | Com monitor externo | desliga (`~/.myscripts/hypr/lid.sh`) | continua ligada, sessão segue no externo |
  | Sem externo, na bateria | — | suspende (`systemd-logind`) |
  | Sem externo, na tomada | — | apenas bloqueia a sessão |

  Abrir a tampa sempre religa o painel interno.
- **Monitor removido com a tampa fechada:** o `logind` só avalia se a máquina está
  "docked" no instante em que a tampa fecha — ele não reavalia depois. Sem isso, puxar
  o cabo do monitor com a tampa fechada deixaria o notebook acordado e sem vídeo dentro
  da mochila. O `monitor-guard.sh` (iniciado pelo autostart do Hyprland, `autostart.lua`) escuta o
  socket de eventos e suspende quando não sobra saída de vídeo **e** a tampa está
  fechada. Precisa do `socat`.
- **Bateria crítica:** o UPower avisa em 20% / 8% e desliga a máquina em 3%. Um daemon
  (`battery-notify.service`) envia as notificações, e o widget da waybar pisca abaixo
  de 15%.
- **Ociosidade** (`hypridle.conf`, vale para os dois chassis): escurece em 2,5 min,
  bloqueia em 5 min, desliga a tela em 5,5 min e suspende em 30 min.
- **Touchpad:** `disable_while_typing`, `clickfinger_behavior` (1/2/3 dedos = botão
  esquerdo/direito/meio), tap-to-click e drag lock.
- **Teclado interno ABNT2:** o teclado do notebook (`at-translated-set-2-keyboard`, nome
  padrão em quase todo notebook) usa `br` ABNT2; teclados externos continuam `us-intl`
  (`hypr/.config/hypr/input.lua`).
- **Teclas de hardware:** brilho do teclado (`XF86KbdBrightness*`), modo avião
  (`XF86RFKill`) e suspender (`XF86Sleep`).

> As regras de notebook ficam em `hypr/.config/hypr/laptop.lua`, carregado sempre.
> Em desktop nada ali casa com um dispositivo real, então é inofensivo.

#### Modos de energia

O módulo da waybar (ícone ao lado do brilho) abre um **menu** com os modos; rolar o
mouse sobre ele ou `SUPER+SHIFT+P` alterna. Ele **só aparece em notebook** (com
bateria). Quem aplica é o `/usr/local/bin/power-mode` (`modules/post/laptop/power-mode`),
genérico para qualquer fabricante: **cada notebook mostra os modos que o firmware
dele tem**.

| Modo | Perfil do firmware (`platform_profile`) | CPU (EPP) | No NitroSense |
| --- | --- | --- | --- |
| 󰌪 Econômico | `low-power` | `power` | Eco (só alguns Predator) |
| 󰖔 Silencioso | `quiet` (ou `cool`) | `balance_power` | Quiet |
| 󰾅 Equilibrado | `balanced` | `balance_performance` | Default |
| 󰓅 Desempenho | `balanced-performance` | `balance_performance` | Extreme |
| 󱐋 Turbo | `performance` | `performance` | Turbo |

- **Como ele descobre os modos:** o kernel nem sempre diz a verdade. No Acer, o driver
  anuncia os 5 perfis em todo Nitro/Predator, mas o firmware do Nitro 5 AN515-57 só
  aceita 4 (sem Econômico). Então o `power-mode probe` testa cada perfil anunciado (o
  firmware devolve erro no que não suporta) e guarda só os que funcionam. O menu da
  waybar é gerado a partir disso (`/var/lib/power-mode/menu.xml`).
- **O teste só roda na tomada:** na bateria alguns firmwares recusam de propósito os
  modos fortes (no Nitro: Silencioso, Desempenho e Turbo). Ele roda na instalação e,
  se ela foi na bateria, no primeiro boot na tomada (e de novo quando o kernel muda).
  Para refazer: `sudo power-mode probe` (depois, reinicie a waybar).
- **Na bateria:** escolher um modo que o firmware recusa mostra um aviso; ao ligar na
  tomada, o modo escolhido é reaplicado sozinho (regra udev), e também no boot.
- Sem `platform_profile`, sobram Econômico / Equilibrado / Turbo apenas pelo EPP.
- Substitui o `power-profiles-daemon`, que é desativado e mascarado (ele só tem três
  perfis e regravaria o `platform_profile`, brigando com o Desempenho).
- **Acer Nitro / Predator:** o kernel só expõe os modos do NitroSense/PredatorSense nos
  modelos da tabela dele. Nos demais (ex.: Nitro 5 AN515-56/57, modelo N20C1) o
  instalador grava `options acer_wmi predator_v4=1` em
  `/etc/modprobe.d/acer-wmi-gaming.conf` — **só** se os perfis não existirem e só se
  a opção resolver. A tecla NitroSense também troca o modo (a waybar acompanha).
  Conferir: `power-mode list` e `cat /var/lib/power-mode/supported`.

--- | --- | --- |
| 󰌪 Econômico | `low-power` (ou `quiet`/`cool`) | `power` |
| 󰾅 Equilibrado | `balanced` | `balance_performance` |
| 󰓅 Desempenho | `balanced-performance` | `balance_performance` |
| 󱐋 Turbo | `performance` | `performance` |

- Só aparecem os modos que o firmware oferece (ex.: ThinkPads não têm Desempenho).
  Sem `platform_profile`, sobram Econômico / Equilibrado / Turbo apenas pelo EPP.
- O modo escolhido é reaplicado no boot (`power-mode-restore.service`) e ao ligar ou
  desligar da tomada (regra udev). Alguns firmwares recusam Turbo na bateria: o
  widget avisa e, ao voltar para a tomada, o Turbo é reaplicado.
- Substitui o `power-profiles-daemon`, que é desativado e mascarado (ele só tem três
  perfis e regravaria o `platform_profile`, brigando com o Desempenho).
- **Acer Nitro / Predator:** o kernel só expõe os modos do NitroSense/PredatorSense nos
  modelos da tabela dele. Nos demais (ex.: Nitro 5 AN515-56/57, modelo N20C1) o
  instalador grava `options acer_wmi predator_v4=1` em
  `/etc/modprobe.d/acer-wmi-gaming.conf` — **só** se os perfis não existirem e só se
  a opção resolver. A tecla NitroSense também troca o modo (a waybar acompanha).
  Conferir: `cat /sys/firmware/acpi/platform_profile_choices`.

---

### Modo Gaming

Por padrão, o `install.sh` instala um conjunto de apps de **produtividade**
(Obsidian, Xournal++, Zathura, OCR/Tesseract, etc.). Para uma máquina dedicada a
**jogos**, use a flag `--gaming`:

```bash
./install.sh --gaming
```

O que muda no modo gaming:

- **Remove** os apps de produtividade citados acima (não são instalados).
- **Adiciona** a stack de jogos: `steam` (+ `steam-native-runtime`), `gamemode`,
  `mangohud`, `lutris`, `heroic-games-launcher`, `prismlauncher` (Minecraft),
  `gamescope`, `vkbasalt`, `goverlay`, `protonplus` (gerenciador do Proton-GE) e
  suporte a controles (`xpadneo-dkms`, `game-devices-udev`).
- O usuário é adicionado ao grupo `gamemode` automaticamente.
- Adiciona o repositório do **CachyOS** e, a partir dele, instala:
  - o kernel otimizado **`linux-cachyos`** (+ headers) — o `linux-lts` é mantido como
    fallback. O GRUB é regenerado, mas tornar o CachyOS o kernel **padrão** de boot é
    um passo manual — veja [Definir o kernel CachyOS como padrão](#definir-o-kernel-cachyos-como-padrão-grub).
  - a sessão **`gamescope-session-cachyos`** (Steam Big Picture estilo Steam Deck),
    **somente em desktop** — veja [Modo Steam](#modo-steam-sessão-gamescope).

> O kernel e a sessão Steam só são instalados se o repositório do CachyOS for
> adicionado com sucesso (precisa de conexão durante a instalação).

> O restante do ambiente (Hyprland, terminal, dev tools, navegador, Discord, áudio,
> etc.) é o mesmo nos dois modos. A flag pode ser combinada com `--gpu`, por exemplo:
> `./install.sh --gaming --gpu nvidia`.

---

### SSD secundário (Workspace) e snapshots

O `./pre.sh` procura um **segundo SSD vazio** (sem partições nem sistema de arquivos).
Se encontrar, mostra modelo, série e tamanho e **pergunta** se ele deve virar o
*Workspace* — nada é formatado sem digitar `FORMATAR <série>`. Sem SSD vazio, ou com
o Workspace já configurado, a etapa é pulada. Para testar sem alterar nada:

```bash
sudo bash modules/pre/04_workspace_ssd.sh --user "$USER" --dry-run [--device /dev/sdX]
```

O SSD vira um Btrfs **independente** do sistema (label `Workspace`, `compress=zstd:3`),
montado em `~/Workspace`, com os subvolumes:

| Subvolume | Conteúdo | Snapshots |
| --- | --- | --- |
| `@workspace` | `code`, `Projects`, `bancada`, `notes`, `Documents`, `Downloads`, `Pictures`, `Videos`, `Music`, `models` | automáticos (`workspace`) |
| `@development` | Android SDK/AVDs (sem CoW), toolchains do PlatformIO, Bottles | manuais (`development`) |
| `@cache` | caches do Gradle, PlatformIO e Playwright | nenhum |
| `@games` | `~/Games`, PrismLauncher | nenhum |
| `@docker` / `@containerd` | `/var/lib/docker` e `/var/lib/containerd` | nenhum |

Os caminhos **não mudam**: as pastas são *bind mounts* (`~/code`, `~/Android`…), os
dados internos de ferramentas são symlinks (`~/.gradle/caches`…) e o Docker é montado
no próprio `/var/lib/docker`. Sem o SSD o sistema inicia normalmente (`nofail`): os
pontos de montagem ficam vazios e imutáveis (`chattr +i`) e Docker/containerd não
iniciam. Num sistema já em uso os dados são copiados (rsync + checksum) e os originais
ficam em `~/.pre-ssd2` até você apagar.

Snapshot manual antes de atualizar um SDK ou o Fusion:

```bash
snapper -c development create -d "antes da atualização" --cleanup-algorithm number
```

A política de snapshots (`modules/pre/05_snapshots.sh`) usa faixas `mín-máx`: guarda
até o máximo e, se o disco ficar com menos de 25% livre, apaga os mais antigos até o
mínimo. O `~/.cache` vira um subvolume próprio, fora dos snapshots da home.

| Config | Horários | Diários | Semanais | Mensais | pacman (pre/post) |
| --- | --- | --- | --- | --- | --- |
| `root` | — | 2–5 | 0–2 | — | 4–10 |
| `home` | 2–6 | 3–7 | 0–2 | — | — |
| `workspace` | 4–12 | 3–7 | 1–4 | 0–2 | — |
| `development` | — | — | — | — | manuais 2–5 |

> No Windows, **não inicialize nem formate** o disco do Workspace pelo Gerenciamento
> de Disco: o Windows não lê Btrfs e o mostra como "não alocado".

## Instalações Opcionais

Você pode adicionar componentes extras ao seu sistema utilizando os comandos abaixo.

### SDDM

O gerenciador de login **SDDM** é instalado e ativado **por padrão** pelo `install.sh`
(não há mais flag `--sddm`). Ele é o que permite escolher a sessão no login (Hyprland,
e o modo Steam quando em `--gaming`).

**Configuração do Tema (Astronaut Theme):**
Após a instalação, configure o tema seguindo os passos manuais abaixo:

1. Clone o repositório do tema diretamente para o diretório de temas do SDDM:

```bash
sudo git clone -b master --depth 1 https://github.com/PedroNeto05/sddm-astronaut-theme.git /usr/share/sddm/themes/sddm-astronaut-theme
```

1. Copie as fontes incluídas no tema para o diretório de fontes do seu sistema:

```bash
sudo cp -r /usr/share/sddm/themes/sddm-astronaut-theme/Fonts/* /usr/share/fonts/
```

1. Configure o SDDM para utilizar o novo tema. Edite ou crie o arquivo `/etc/sddm.conf` e adicione as seguintes linhas:

```text
[Theme]
Current=sddm-astronaut-theme
```

1. Para habilitar o teclado virtual na tela de login, edite ou crie o arquivo `/etc/sddm.conf.d/virtualkbd.conf` com o seguinte conteúdo:

```text
[General]
InputMethod=qtvirtualkeyboard
```

### Instalação do Plymouth

Se desejar instalar o Plymouth para personalizar a tela de carregamento de boot, execute o comando abaixo e siga as instruções apresentadas:

```bash
./install.sh --plymouth
```

**Atenção:** Para que a animação do Plymouth funcione corretamente durante o boot, você precisa realizar duas configurações manuais no sistema:

#### 1. Adicionar o hook no `mkinitcpio.conf`

Edite o arquivo `/etc/mkinitcpio.conf` e adicione `plymouth` à linha dos `HOOKS`, preferencialmente logo após o `udev`. A linha deve ficar parecida com isto:

```text
HOOKS=(base udev plymouth autodetect modconf kms keyboard keymap consolefont block filesystems fsck)
```

Após salvar o arquivo, é necessário regenerar a imagem do initramfs executando:

```bash
plymouth-set-default-theme -R green_blocks
```

#### 2. Adicionar opções de arranque do kernel

É obrigatório adicionar as opções `quiet` e `splash` aos parâmetros de inicialização do seu gerenciador de boot.

**Exemplo de configuração no rEFInd:**
Abra o arquivo de configuração de parâmetros do rEFInd, que geralmente fica localizado em `/boot/refind_linux.conf`.

Adicione `quiet splash` no final das opções de inicialização padrão. O arquivo editado deve ficar parecido com isto:

```text
"Boot with standard options"  "rw root=UUID=xxxx-xxxx-xxxx-xxxx quiet splash"
"Boot to single-user mode"    "rw root=UUID=xxxx-xxxx-xxxx-xxxx single"
"Boot with minimal options"   "ro root=UUID=xxxx-xxxx-xxxx-xxxx"
```

**Exemplo de configuração no GRUB:**

Abra o arquivo de configuração do GRUB, que geralmente fica localizado em `/etc/default/grub`.

Adicione `quiet splash` ao parâmetro `GRUB_CMDLINE_LINUX_DEFAULT`. O arquivo editado deve ficar parecido com isto:

```text
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"
```

Caso já existam outras opções configuradas, apenas acrescente `quiet splash` ao final:

```text
GRUB_CMDLINE_LINUX_DEFAULT="loglevel=3 quiet splash"
```

Após salvar o arquivo, atualize a configuração do GRUB executando:

```bash
sudo update-grub
```

Em algumas distribuições (como Arch Linux), utilize:

```bash
sudo grub-mkconfig -o /boot/grub/grub.cfg
```

### Estilização do rEFInd

**Nota:** Os passos abaixo pressupõem que você já possua o rEFInd instalado no seu sistema (seja através do `archinstall` ou via `pacman`). Aqui faremos apenas a estilização visual do gerenciador de boot.

**Configuração do Tema (Tokyo Night):**
Para aplicar o tema personalizado, siga os passos abaixo:

1. Crie o diretório de temas do rEFInd, caso ele ainda não exista:

```bash
sudo mkdir -p /boot/EFI/refind/themes
```

1. Clone o repositório do tema Tokyo Night dentro do diretório criado:

```bash
sudo git clone https://github.com/PedroNeto05/rEFInd-tokyo-night.git /boot/EFI/refind/themes/rEFInd-tokyo-night
```

1. Edite o arquivo principal de configuração do rEFInd (geralmente localizado em `/boot/EFI/refind/refind.conf` ou `/boot/EFI/refind.conf`) e adicione a seguinte linha no final do arquivo para ativar o tema:

```text
include themes/rEFInd-tokyo-night/theme.conf
```

#### Configurações Recomendadas

Para garantir o melhor visual e funcionamento do rEFInd, recomenda-se fazer as seguintes modificações no seu arquivo de configuração do rEFInd:

```text
timeout 10
use_graphics_for linux
dont_scan_dirs /EFI/Boot /EFI/BOOT
dont_scan_files bootx64.efi
default_selection vmlinuz-linux
hideui label, arrows, hints, editor
```

### Estilização do GTK

Escolha o tema e fonte no GTK settings (jetbrainsNerd Mono Bold 11)

### Estilização do QT

instale o tema no Kvantum Manager esta localizado em ~/.theme

Troque o tema para Kvantum em qt5 e qt6 settings e escolha a fonte (jetbrainsNerd Mono Bold 11)

---

## Configurações Manuais por Hardware

Estas configurações dependem do hardware específico da máquina e **não são feitas
automaticamente** pelos scripts (para não afetar máquinas com hardware diferente que
usam este mesmo repositório). Aplique-as apenas na máquina correspondente.

### Configuração da GPU NVIDIA (Hyprland)

Os pacotes da NVIDIA (veja [Seleção de CPU e GPU](#seleção-de-cpu-e-gpu)) são
instalados automaticamente quando uma GPU NVIDIA é detectada (ou ao usar
`--gpu nvidia`), e os serviços `nvidia-suspend`/`nvidia-resume`/`nvidia-hibernate`
são habilitados. As variáveis de ambiente do Hyprland também são automáticas (passo 3).

> **Notebook com GPU híbrida:** pule os passos 1 e 2. A sessão roda na iGPU e a
> NVIDIA não precisa subir cedo no boot — veja [GPU híbrida](#gpu-híbrida-notebook-com-intelamd--nvidia).

Em **desktop** só com NVIDIA, faça o seguinte:

#### 1. Carregar os módulos da NVIDIA no initramfs

Edite `/etc/mkinitcpio.conf` e adicione os módulos da NVIDIA à linha `MODULES`:

```text
MODULES=(nvidia nvidia_modeset nvidia_uvm nvidia_drm)
```

Em seguida, regenere o initramfs:

```bash
sudo mkinitcpio -P
```

#### 2. Ativar o modeset (DRM)

Os drivers recentes já habilitam o modeset por padrão. Para garantir, crie o arquivo
`/etc/modprobe.d/nvidia.conf` com:

```text
options nvidia_drm modeset=1
```

#### 3. Variáveis de ambiente do Hyprland (automático)

O `environment.lua` detecta as GPUs ao iniciar o Hyprland. Quando a NVIDIA é a GPU
principal (desktop só NVIDIA, ou notebook com MUX em modo dGPU), ele define
`LIBVA_DRIVER_NAME=nvidia`, `__GLX_VENDOR_LIBRARY_NAME=nvidia` e `NVD_BACKEND=direct`.
Nas outras máquinas nada disso é definido, então o mesmo arquivo serve para todas. Mais detalhes na
[wiki do Hyprland sobre NVIDIA](https://wiki.hypr.land/Nvidia/).

### GPU híbrida (notebook com Intel/AMD + NVIDIA)

Detectado sozinho pelo `environment.lua` ao iniciar o Hyprland:

- A sessão roda na **iGPU**, a que liga o painel do notebook. A NVIDIA fica dormindo
  (economiza vários watts na bateria) e só acorda para quem pedir.
- Para rodar um app ou jogo na NVIDIA: `prime-run <app>`. Na Steam, nas opções de
  inicialização do jogo: `prime-run %command%`.
- Em muitos notebooks gamer a **HDMI sai direto da NVIDIA** (é o caso do Acer Nitro 5:
  painel interno na Intel, HDMI na RTX). O Hyprland só enxerga monitor de uma placa que
  esteja no `AQ_DRM_DEVICES`, então toda GPU secundária com saída externa entra na
  lista, depois da iGPU. Resultado: **plugar e desplugar o monitor funciona a qualquer
  hora**, sem configurar nada. A Intel continua renderizando a área de trabalho; a RTX
  só faz a saída da HDMI (jogos com `prime-run` renderizam na RTX).
- Saídas ligadas na Intel (ex.: USB-C com DisplayPort, quando o modelo tem) funcionam
  sempre, sem envolver a NVIDIA.
- **Bateria:** com a HDMI na lista o Hyprland mantém a placa aberta. Normalmente a NVIDIA
  dorme mesmo assim, mas há relatos de ela ficar acordada (sobretudo depois de desplugar
  um monitor, bug do driver que só sai com reboot). Para conferir:

  ```bash
  cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_status   # suspended = dormindo
  ```

  Se ficar `active` sem monitor e sem jogo aberto, e você preferir bateria a
  plug-and-play, crie o arquivo `~/.config/hypr/igpu-only` e faça logout/login: a
  NVIDIA só entra se já houver monitor ligado nela no login (monitor plugado depois só
  aparece no próximo login). Apague o arquivo para voltar ao padrão.
- O ditado por voz carrega o modelo na GPU só durante a transcrição
  (`VOXTYPE_GPU_ISOLATION`), para não segurar a dGPU acordada.
- Em notebook com NVIDIA RTX 30 ou mais nova, o `nvidia-powerd` (Dynamic Boost) é
  habilitado.

O endereço PCI `0000:01:00.0` pode variar; veja com `lspci -D | grep -i nvidia`.

### Overclock / Undervolt da GPU AMD (CoreCtrl)

O `corectrl` é instalado e configurado (regra polkit + autostart) **apenas em desktop com
GPU AMD** (veja [Detecção de notebook](#detecção-de-notebook)). Por padrão, porém,
ele apenas **monitora** a GPU. Para que ele possa **controlar** clocks, curva de
ventoinha e undervolt, é preciso liberar o recurso *Overdrive* do driver `amdgpu`
adicionando um parâmetro ao kernel:

```text
amdgpu.ppfeaturemask=0xffffffff
```

Adicione esse parâmetro à linha de comando do kernel conforme o seu bootloader:

- **GRUB:** edite `GRUB_CMDLINE_LINUX_DEFAULT` em `/etc/default/grub` e regenere com
  `sudo grub-mkconfig -o /boot/grub/grub.cfg`.
- **UKI / mkinitcpio:** edite `/etc/kernel/cmdline` e regenere com `sudo mkinitcpio -P`.

> Habilitar a máscara não altera nada sozinho — apenas destrava os ajustes no CoreCtrl.
> Use overclock/undervolt com moderação (ajustes agressivos podem travar a tela).

### Definir o kernel CachyOS como padrão (GRUB)

No modo `--gaming`, o kernel `linux-cachyos` é instalado e o GRUB é regenerado, mas o
sistema **continua iniciando pelo kernel anterior** (`linux-lts`) por padrão. O
`linux-lts` é mantido de propósito como fallback. Para tornar o CachyOS o padrão:

1. Edite `/etc/default/grub` e ajuste estas linhas (para o GRUB lembrar a última
   escolha do menu):

   ```text
   GRUB_DEFAULT=saved
   GRUB_SAVEDEFAULT=true
   ```

2. Regenere a configuração do GRUB:

   ```bash
   sudo grub-mkconfig -o /boot/grub/grub.cfg
   ```

3. Reinicie e, no menu do GRUB, escolha a entrada do **CachyOS** uma vez. A partir daí
   ela será lembrada como padrão.

> Se algum dia o CachyOS apresentar problemas (kernels de ponta podem regredir),
> basta escolher o `linux-lts` no menu do GRUB para voltar a um boot estável.

### Bluetooth em dual boot com o Windows

Windows e Linux usam o mesmo adaptador Bluetooth (mesmo endereço), mas cada sistema
guarda a sua própria chave de pareamento. O aparelho (caixa de som, fone) só guarda
**uma** chave por endereço, então alternar entre os sistemas pode invalidar a chave
do Linux. Além disso, a JBL Xtreme tem exigências próprias na conexão de áudio. Os
problemas e as correções:

| Sintoma | O que aparece em `journalctl -u bluetooth` | Causa | Correção |
| --- | --- | --- | --- |
| `Connection Failed: Unknown error` | `connect to XX:XX:...: Permission denied (13)` e `Too many levels of symbolic links (40)` | Chaves de pareamento diferentes no Windows e no Linux | Copiar a chave do Windows para o Linux (abaixo) |
| `Connection Failed: br-connection-busy`, ou a caixa conectada só no viva-voz (também na volta da suspensão) | `No reply to SetConfiguration request`; às vezes `a2dp-sink profile connect failed ... Device or resource busy` | Quando o PC inicia o áudio (A2DP), a caixa fecha a negociação e tenta fazer a dela; às vezes o `bluetoothd` 5.87 fica preso nesse estado | Automática: o `bt-a2dp-watchdog.service` vê a caixa conectada sem A2DP por 15 s, pede o A2DP e, se falhar, reinicia o `bluetoothd` (até 4 vezes em 10 min); quando o A2DP volta, ele troca o perfil para `a2dp-sink`. Ver ações: `journalctl -t bt-a2dp-watchdog`. Manual: `systemctl restart bluetooth` |
| A caixa liga mas não reconecta sozinha | nada; no `btmon`, a caixa busca *Handsfree Audio Gateway* e desconecta | O PC não anunciava o viva-voz (HFP AG) | Já resolvido: `wireplumber/.config/wireplumber/wireplumber.conf.d/52-bluez-hfp-ag.conf` liga o HFP AG |
| Som ruim, mono (perfil "Headset Head Unit") | no kernel, `corrupted SCO packet` | O HFP chegou antes do A2DP e o WirePlumber ficou no viva-voz | O vigia troca sozinho quando o A2DP sobe. Manual: `pactl set-card-profile bluez_card.B8_D5_0B_A7_5B_6F a2dp-sink` |
| Papel de parede preto depois da suspensão | no kernel, `amdgpu: PCI CONFIG reset` | A GPU é reiniciada ao acordar e o hyprpaper não redesenha | `after_sleep_cmd` do `hypridle.conf` roda `~/.myscripts/hypr/after-sleep.sh`, que reinicia o hyprpaper |

> Prefira deixar a **caixa** reconectar sozinha (desligar e ligar) em vez de clicar em
> conectar no blueman: quando ela inicia, conecta o viva-voz e depois o A2DP sem a
> disputa que trava o `bluetoothd`.

**Sincronizar as chaves (rodar no Linux):**

```bash
sudo bash ~/.myscripts/bluetooth/bt-sync-windows-keys.sh
```

O script monta a partição do Windows **somente leitura**, faz backup dos pareamentos
do Linux em `/root/bluetooth-backup-<data>` e copia a chave do Windows apenas para os
aparelhos já pareados nos dois sistemas. Nenhuma chave aparece no terminal. Ele
detecta sozinho o adaptador e a partição do Windows; se algo não for encontrado,
defina `ADAPTER=XX:XX:...` e/ou `WIN_DEV=/dev/sdXN` antes do comando.

Ordem para um aparelho novo: pareie **primeiro no Linux**, depois no Windows, volte
ao Linux e rode o script. A partir daí os dois sistemas conectam sem refazer o
pareamento. Se o aparelho for pareado de novo no Windows, rode o script outra vez.

> Aparelhos BLE (Low Energy) não são cobertos pelo script. Aparelhos de áudio
> comuns, como caixas de som e fones, usam Bluetooth clássico e funcionam.

### Modo Steam (sessão gamescope)

No modo `--gaming` é instalada a sessão **`gamescope-session-cachyos`** — o "Big
Picture" estilo Steam Deck (Gaming Mode) baseada na do SteamOS. Ela funciona em
paralelo ao Hyprland.

> Esta sessão **não é instalada em notebook**, por ser pensada para uso em TV/desktop.
> O binário `gamescope` continua disponível para uso avulso.

**Pré-requisito:** um display manager para escolher a sessão no login. O **SDDM** já é
instalado e ativado por padrão (veja [SDDM](#sddm)), então isso já está coberto.

**Como usar:**

- **Escolher no login:** na tela do SDDM, selecione entre **Hyprland** e a sessão
  **gamescope** (Steam) antes de entrar.
- **Sair do Steam para o desktop:** dentro do Steam (Gaming Mode), use o menu de
  energia → *Switch to Desktop*. Isso chama o `steamos-session-select`, que volta para
  a sessão de desktop.

> Observação: o `steamos-session-select` alterna para a sessão "desktop" configurada
> (padrão do SteamOS é o Plasma). Para que o "Switch to Desktop" volte ao **Hyprland**,
> pode ser necessário ajustar a sessão desktop alvo. A paridade total com o Steam Deck
> (retorno automático ao Gaming Mode, autologin) depende de configuração adicional e
> não é coberta automaticamente.
