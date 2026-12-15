#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────
#  ◆ QEMULIVE — Linux
#  Démarre un disque, une clé USB ou une image dans une VM QEMU.
#  100 % bash. Tourne sur lsblk, qemu-system-x86_64 et (pour l'UEFI) OVMF.
#
#  Lancement :  chmod +x QEMULIVE.sh && ./QEMULIVE.sh
# ─────────────────────────────────────────────────────────────────────

if [ -z "${BASH_VERSION:-}" ]; then echo "Lancez ce script avec bash : bash QEMULIVE.sh"; exit 1; fi
if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 3) )); then
  echo "Bash 4.3 ou plus récent est requis."; exit 1
fi
case "$(locale charmap 2>/dev/null)" in UTF-8|utf8) ;; *) export LC_ALL=C.UTF-8 ;; esac

VERSION="1.0"
CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/qemulive"
CONF="$CONF_DIR/config"
mkdir -p "$CONF_DIR" 2>/dev/null
WORK=""
COLS=80
XH=0

# ── Palette (vert émeraude) : tout se règle ici ──────────────────────
R=$'\e[0m'; B=$'\e[1m'
C_ACC=$'\e[38;2;52;211;153m'
C_TXT=$'\e[38;2;226;238;231m'
C_DIM=$'\e[38;2;122;145;134m'
C_LINE=$'\e[38;2;50;76;64m'
C_OK=$'\e[38;2;134;239;172m'
C_ERR=$'\e[38;2;240;113;120m'
C_WARN=$'\e[38;2;250;204;21m'
# dégradé du titre : départ → arrivée (R G B)
G_FROM=(110 231 183); G_TO=(16 160 110)

# ── Réglages ─────────────────────────────────────────────────────────
MEM=auto; CORES=auto; BUS=sata; GPU=virtio; DISP=gtk; KVM=auto
L_KIND=""; L_TGT=""; L_FW=""; L_NET=1; L_ACC=ro; L_FMT=raw; L_ISO=0

# État de la VM en cours de configuration
KIND=""; TGT=""; TLABEL=""; PT=""; SYSD=0; FMT=raw; ISO=0
FW=""; NET=""; ACCESS=""
OVMF_CODE=""; OVMF_VARS=""; OVMF_BIOS=""
RAM_MB=0; NCORES=1; KVM_ON=0; NEED_ROOT=0
declare -A SYS=() P=()
declare -a D_NAME D_SIZE D_MODEL D_TRAN D_PT D_MNT D_VT QCMD

have() { command -v "$1" >/dev/null 2>&1; }

load_config() {
  [[ -f $CONF ]] && source "$CONF"
  [[ $MEM == auto || $MEM =~ ^[0-9]+$ ]] || MEM=auto
  [[ $CORES == auto || $CORES =~ ^[0-9]+$ ]] || CORES=auto
  [[ $BUS =~ ^(ide|sata|usb|nvme|virtio)$ ]] || BUS=sata
  [[ $GPU =~ ^(virtio|std|vmware)$ ]] || GPU=virtio
  [[ $DISP =~ ^(gtk|sdl)$ ]] || DISP=gtk
  [[ $KVM == off ]] || KVM=auto
}

save_config() {
  local k
  for k in MEM CORES BUS GPU DISP KVM L_KIND L_TGT L_FW L_NET L_ACC L_FMT L_ISO; do
    printf '%s=%q\n' "$k" "${!k}"
  done >"$CONF"
}

# ── Affichage ────────────────────────────────────────────────────────
rep() { local s; printf -v s '%*s' "$2" ''; printf '%s' "${s// /$1}"; }
cur_off() { printf '\e[?25l'; }
cur_on() { printf '\e[?25h'; }
term_cols() { local r c; read -r r c < <(stty size 2>/dev/null); [[ $c =~ ^[0-9]+$ ]] || c=80; COLS=$c; }
trunc() { local s=$1 w=$2; (( w < 8 )) && w=8; (( ${#s} > w )) && s="${s:0:w-1}…"; printf '%s' "$s"; }
yn() { (( $1 )) && printf 'oui' || printf 'non'; }
padv() { local s=$1 w=$2; (( ${#s} > w )) && s="${s:0:w-1}…"; printf -v PAD '%s%*s' "$s" $(( w - ${#s} )) ''; }

grad() {
  local s=$1 n=${#1} i d r g b out=""
  d=$(( n > 1 ? n - 1 : 1 ))
  for (( i = 0; i < n; i++ )); do
    r=$(( G_FROM[0] + (G_TO[0] - G_FROM[0]) * i / d ))
    g=$(( G_FROM[1] + (G_TO[1] - G_FROM[1]) * i / d ))
    b=$(( G_FROM[2] + (G_TO[2] - G_FROM[2]) * i / d ))
    out+=$'\e[38;2;'"${r};${g};${b}m${s:i:1}"
  done
  printf '%s%s' "$out" "$R"
}

dot() { local c=$C_ERR; (( $2 )) && c=$C_OK; printf '%s%s %s●%s' "$C_TXT" "$1" "$c" "$R"; }

hdr_body() {
  vm_params
  local q=0 o=0 k=0 w
  have qemu-system-x86_64 && q=1
  find_ovmf && o=1
  [[ -e /dev/kvm ]] && k=1
  printf '\n'
  printf '  %s%s%s\e[31G%s│%s  %sv%s · Linux%s\n' "$B" "$(grad '◆ Q E M U L I V E')" "$R" "$C_LINE" "$R" "$C_DIM" "$VERSION" "$R"
  printf '  %s  %s  %s\e[31G%s│%s  %s%s Go · %s cœurs · %s%s\n' \
    "$(dot qemu "$q")" "$(dot ovmf "$o")" "$(dot kvm "$k")" "$C_LINE" "$R" "$C_TXT" "$(( RAM_MB / 1024 ))" "$NCORES" "$BUS" "$R"
  w=$(( COLS - 4 )); (( w > 72 )) && w=72
  printf '  %s%s%s\n' "$C_LINE" "$(rep '─' "$w")" "$R"
}
hdr() { term_cols; printf '\e[H\e[2J\e[3J'; hdr_body; }

section()  { printf '\n  %s%s%s  %s%s%s%s\n\n' "$C_ACC" "$1" "$R" "$B" "$C_TXT" "$2" "$R"; }
say_ok()   { printf '  %s✓%s %s\n' "$C_OK" "$R" "$*"; }
say_err()  { printf '  %s✗ %s%s\n' "$C_ERR" "$*" "$R"; }
say_warn() { printf '  %s!%s %s\n' "$C_WARN" "$R" "$*"; }
say_dim()  { printf '  %s%s%s\n' "$C_DIM" "$*" "$R"; }
step()     { printf '  %s›%s %s\n' "$C_ACC" "$R" "$*"; }
kv()       { padv "$1" 10; printf '  %s%s%s%s%s\n' "$C_DIM" "$PAD" "$C_TXT" "$2" "$R"; }

drain() { local x; while IFS= read -rsn1 -t 0.01 x; do :; done; }
pause() { drain; cur_on; printf '\n  %sAppuyez sur une touche…%s' "$C_DIM" "$R"; IFS= read -rsn1 _; printf '\n'; drain; }

# read_key [timeout] → KEY (TIMEOUT si rien n'a été tapé)
read_key() {
  local c="" s="" rc=0
  KEY=""
  if [[ -n ${1:-} ]]; then IFS= read -rsn1 -t "$1" c; rc=$?; else IFS= read -rsn1 c; rc=$?; fi
  (( rc > 128 )) && { KEY=TIMEOUT; return; }
  if [[ $c == $'\e' ]]; then
    IFS= read -rsn2 -t 0.05 s
    case $s in
      '[A'|'OA') KEY=UP ;;   '[B'|'OB') KEY=DOWN ;;
      '[C'|'OC') KEY=RIGHT ;; '[D'|'OD') KEY=LEFT ;;
      '') KEY=ESC ;;
      *) KEY=OTHER; drain ;;
    esac
  elif [[ -z $c ]]; then KEY=ENTER
  else KEY=$c; fi
}

# menu <sélection par défaut> <entrées…>  →  REPLY_IDX (-1 = Échap)
menu() {
  local sel=${1:-0}; shift
  local -a it=("$@"); local n=${#it[@]} i
  (( sel >= n || sel < 0 )) && sel=0
  cur_off
  while :; do
    for (( i = 0; i < n; i++ )); do
      if (( i == sel )); then printf '\e[2K  %s❯%s %s%s%s%s\n' "$C_ACC" "$R" "$B" "$C_TXT" "${it[i]}" "$R"
      else printf '\e[2K    %s%s%s\n' "$C_DIM" "${it[i]}" "$R"; fi
    done
    printf '\e[2K\n\e[2K  %s↑↓ naviguer · Entrée valider · Échap retour%s' "$C_LINE" "$R"
    read_key
    case $KEY in
      UP|k)        sel=$(( (sel - 1 + n) % n )) ;;
      DOWN|j)      sel=$(( (sel + 1) % n )) ;;
      ENTER|RIGHT) REPLY_IDX=$sel; break ;;
      ESC|LEFT)    REPLY_IDX=-1; break ;;
      [1-9])       if (( KEY <= n )); then REPLY_IDX=$(( KEY - 1 )); break; fi ;;
    esac
    printf '\r\e[%dA' $(( n + 1 ))
  done
  printf '\n'
  cur_on
}

ask() {
  printf '  %s%s%s\n' "$C_TXT" "$1" "$R"
  cur_on
  IFS= read -r -e -p "  › " -i "${2:-}" ANSWER
}

cycle() {
  local -n _v=$1; shift
  local -a l=("$@"); local i
  for i in "${!l[@]}"; do [[ ${l[i]} == "$_v" ]] && break; done
  _v=${l[(i + 1) % ${#l[@]}]}
}

# ── Outils : QEMU, OVMF──────────────────────────────────────────────
pkg_install_qemu() {
  step "Gestionnaire de paquets (mot de passe sudo possible)"
  local S=""; (( EUID != 0 )) && S=sudo
  if   have apt-get;      then $S apt-get update -qq && $S apt-get install -y qemu-system-x86 ovmf
  elif have dnf;          then $S dnf install -y qemu-system-x86 edk2-ovmf
  elif have pacman;       then $S pacman -S --needed --noconfirm qemu-desktop edk2-ovmf
  elif have zypper;       then $S zypper --non-interactive install qemu-x86 qemu-ovmf-x86_64
  elif have apk;          then $S apk add qemu-system-x86_64 ovmf
  elif have xbps-install; then $S xbps-install -Sy qemu ovmf
  else say_err "Gestionnaire de paquets non reconnu : installez QEMU et OVMF à la main."; return 1; fi
  hash -r
}

# Cherche le firmware UEFI : paire CODE/VARS en priorité, sinon un OVMF.fd unique
find_ovmf() {
  OVMF_CODE=""; OVMF_VARS=""; OVMF_BIOS=""
  local p c v
  local -a pairs=(
    /usr/share/OVMF/OVMF_CODE_4M.fd:/usr/share/OVMF/OVMF_VARS_4M.fd
    /usr/share/OVMF/OVMF_CODE.fd:/usr/share/OVMF/OVMF_VARS.fd
    /usr/share/edk2/x64/OVMF_CODE.4m.fd:/usr/share/edk2/x64/OVMF_VARS.4m.fd
    /usr/share/edk2/x64/OVMF_CODE.fd:/usr/share/edk2/x64/OVMF_VARS.fd
    /usr/share/edk2/ovmf/OVMF_CODE.fd:/usr/share/edk2/ovmf/OVMF_VARS.fd
    /usr/share/edk2-ovmf/x64/OVMF_CODE.fd:/usr/share/edk2-ovmf/x64/OVMF_VARS.fd
    /usr/share/qemu/OVMF_CODE.fd:/usr/share/qemu/OVMF_VARS.fd
  )
  for p in "${pairs[@]}"; do
    c=${p%%:*}; v=${p##*:}
    if [[ -f $c && -f $v ]]; then OVMF_CODE=$c; OVMF_VARS=$v; return 0; fi
  done
  for p in /usr/share/qemu/OVMF.fd /usr/share/OVMF/OVMF.fd /usr/share/ovmf/OVMF.fd \
           /usr/share/edk2/x64/OVMF.fd /usr/share/edk2-ovmf/x64/OVMF.fd; do
    if [[ -f $p ]]; then OVMF_BIOS=$p; return 0; fi
  done
  return 1
}

ensure_qemu() {
  have qemu-system-x86_64 && return 0
  say_err "qemu-system-x86_64 est introuvable."; printf '\n'
  menu 0 "L'installer maintenant" "Retour"
  (( REPLY_IDX == 0 )) || return 1
  printf '\n'; pkg_install_qemu; pause
  have qemu-system-x86_64
}

first_check() {
  have qemu-system-x86_64 && return 0
  hdr; section "⚙" "Préparation"
  say_dim "QEMU n'est pas installé."
  say_dim "QEMU et OVMF (firmware UEFI) passent par le gestionnaire de paquets."
  printf '\n'
  menu 0 "Installer maintenant (recommandé)" "Plus tard"
  (( REPLY_IDX == 0 )) || return 0
  printf '\n'; pkg_install_qemu; pause
}

# ── Détection des disques ────────────────────────────────────────────
parse_pairs() {
  local s=$1 re='^[[:space:]]*([A-Z_:-]+)="([^"]*)"(.*)$'
  P=()
  while [[ $s =~ $re ]]; do
    P[${BASH_REMATCH[1]}]=${BASH_REMATCH[2]}
    s=${BASH_REMATCH[3]}
  done
}

# Disques qui portent le système en cours (/, /boot, /home…)
find_sys_disks() {
  SYS=()
  local m src d t
  for m in / /boot /boot/efi /home /usr /var; do
    src=$(findmnt -n -o SOURCE -T "$m" 2>/dev/null) || continue
    src=${src%%\[*}
    [[ -b $src ]] || continue
    while read -r d t; do
      [[ $t == disk ]] && SYS[$d]=1
    done < <(lsblk -nsro NAME,TYPE "$src" 2>/dev/null)
  done
}

scan_disks() {
  D_NAME=(); D_SIZE=(); D_MODEL=(); D_TRAN=(); D_PT=(); D_MNT=(); D_VT=()
  local line n out l m vt model
  while IFS= read -r line; do
    parse_pairs "$line"
    n=${P[NAME]:-}
    [[ ${P[TYPE]:-} == disk && -n $n && $n != zram* ]] || continue
    m=0; vt=0
    out=$(lsblk -nr -o MOUNTPOINT,LABEL "/dev/$n" 2>/dev/null)
    while IFS= read -r l; do
      [[ -n $l && $l != " "* ]] && m=$(( m + 1 ))
      [[ $l == *VTOYEFI* ]] && vt=1
    done <<<"$out"
    model=${P[MODEL]:-}; model=${model//\\x20/ }; model=${model%"${model##*[![:space:]]}"}
    D_NAME+=("$n"); D_SIZE+=("${P[SIZE]:-?}"); D_MODEL+=("$model")
    D_TRAN+=("${P[TRAN]:-}"); D_PT+=("${P[PTTYPE]:-}"); D_MNT+=("$m"); D_VT+=("$vt")
  done < <(lsblk -dn -P -o NAME,SIZE,MODEL,TRAN,PTTYPE,TYPE 2>/dev/null)
}

count_mounted() {
  local c=0 l
  while IFS= read -r l; do [[ -n $l ]] && c=$(( c + 1 )); done < <(lsblk -nr -o MOUNTPOINT "$1" 2>/dev/null)
  printf '%s' "$c"
}

target_info() {
  local n=${TGT#/dev/} sz mdl
  sz=$(lsblk -dnro SIZE "$TGT" 2>/dev/null)
  mdl=$(lsblk -dno MODEL "$TGT" 2>/dev/null); mdl=${mdl%"${mdl##*[![:space:]]}"}
  TLABEL="$n · $sz${mdl:+ · $mdl}"
  PT=$(lsblk -dnro PTTYPE "$TGT" 2>/dev/null)
  find_sys_disks
  SYSD=${SYS[$n]:-0}
}

draw_picker() {
  local sel=$1 spin=$2 i n=${#D_NAME[@]} nm fl row r1 r3 r4 r5 pt c line lab mnt
  hdr_body
  section "◈" "Disque"
  if (( n == 0 )); then
    say_dim "Aucun disque détecté. Branche une clé : la liste se met à jour toute seule."
  fi
  for (( i = 0; i < n; i++ )); do
    nm=${D_NAME[i]}; fl=""
    (( ${SYS[$nm]:-0} )) && fl+="${C_ERR}système${R}  "
    (( ${D_MNT[i]} > 0 )) && fl+="${C_WARN}monté${R}  "
    (( ${D_VT[i]} )) && fl+="${C_ACC}ventoy${R}"
    pt=${D_PT[i]}; [[ $pt == dos ]] && pt=mbr; pt=${pt^^}
    padv "$nm" 9; r1=$PAD
    padv "${D_MODEL[i]:--}" 22; r3=$PAD
    padv "${D_TRAN[i]:--}" 5; r4=$PAD
    padv "${pt:--}" 4; r5=$PAD
    printf -v row '%s %7s  %s %s %s  ' "$r1" "${D_SIZE[i]}" "$r3" "$r4" "$r5"
    if (( i == sel )); then printf '  %s❯%s %s%s%s%s%s\n' "$C_ACC" "$R" "$B" "$C_TXT" "$row" "$R" "$fl"
    else printf '    %s%s%s%s\n' "$C_DIM" "$row" "$R" "$fl"; fi
  done
  if (( sel == n )); then printf '  %s❯%s %s%sFichier image…%s  %sISO, IMG, qcow2, vmdk, vdi, vhd%s\n' "$C_ACC" "$R" "$B" "$C_TXT" "$R" "$C_DIM" "$R"
  else printf '    %sFichier image…  ISO, IMG, qcow2, vmdk, vdi, vhd%s\n' "$C_DIM" "$R"; fi

  if (( sel < n )); then
    printf '\n  %sPartitions de %s%s\n' "$C_DIM" "${D_NAME[sel]}" "$R"
    c=0
    while IFS= read -r line; do
      parse_pairs "$line"
      [[ ${P[TYPE]:-} == part ]] || continue
      c=$(( c + 1 ))
      if (( c > 8 )); then printf '    %s…%s\n' "$C_DIM" "$R"; break; fi
      lab=${P[LABEL]:-}; lab=${lab//\\x20/ }; mnt=${P[MOUNTPOINT]:-}
      padv "${P[NAME]}" 12; r1=$PAD
      padv "${P[FSTYPE]:--}" 9; r3=$PAD
      padv "${lab:--}" 18; r4=$PAD
      printf '    %s%s%s %7s  %s%s %s%s%s%s\n' "$C_TXT" "$r1" "$C_DIM" "${P[SIZE]}" "$r3" "$r4" "$C_WARN" "${mnt:+→ $mnt}" "$R" ""
    done < <(lsblk -n -P -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINT,TYPE "/dev/${D_NAME[sel]}" 2>/dev/null)
    (( c == 0 )) && printf '    %sAucune partition (disque brut ou vide)%s\n' "$C_DIM" "$R"
    (( ${D_VT[sel]} )) && printf '\n  %sVentoy détecté : choisis le disque entier, son menu de boot s'"'"'affichera dans la VM.%s\n' "$C_ACC" "$R"
  fi
  printf '\n  %s↑↓ naviguer · Entrée choisir · Échap retour%s     %s%s scan 2s%s\n' "$C_LINE" "$R" "$C_DIM" "$spin" "$R"
}

pick_file() {
  local f ext
  hdr; section "▤" "Fichier image"
  say_dim "Tape le chemin ou glisse le fichier dans le terminal. Ligne vide = retour."
  printf '\n'
  ask "Chemin :" ""
  f=${ANSWER#"${ANSWER%%[![:space:]]*}"}; f=${f%"${f##*[![:space:]]}"}
  f=${f#\'}; f=${f%\'}; f=${f#file://}; f=${f/#\~/$HOME}
  [[ -z $f ]] && return 1
  if [[ ! -f $f ]]; then say_err "Fichier introuvable : $f"; pause; return 1; fi
  KIND=file; TGT=$(readlink -f -- "$f"); TLABEL=${TGT##*/}; SYSD=0; ISO=0; PT=""
  case ${f,,} in
    *.iso)   FMT=raw; ISO=1 ;;
    *.qcow2) FMT=qcow2 ;;
    *.vmdk)  FMT=vmdk ;;
    *.vdi)   FMT=vdi ;;
    *.vhd)   FMT=vpc ;;
    *.vhdx)  FMT=vhdx ;;
    *)       FMT=raw ;;
  esac
  if [[ $FMT == raw && $ISO == 0 ]] && have blkid; then PT=$(blkid -p -s PTTYPE -o value "$TGT" 2>/dev/null); fi
  return 0
}

# Sélection du disque : rescan toutes les 2 s (branche une clé, elle apparaît)
pick_target() {
  local sel=0 selname="" n i buf spin tick=0
  local frames='⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏'
  find_sys_disks
  cur_off
  printf '\e[H\e[2J\e[3J'
  while :; do
    scan_disks; n=${#D_NAME[@]}
    if [[ $selname == @file ]]; then sel=$n
    elif [[ -n $selname ]]; then
      for (( i = 0; i < n; i++ )); do [[ ${D_NAME[i]} == "$selname" ]] && { sel=$i; break; }; done
    fi
    (( sel > n )) && sel=$n
    term_cols
    spin=${frames:tick:1}; tick=$(( (tick + 1) % 10 ))
    buf=$(draw_picker "$sel" "$spin")
    printf '\e[H%s\e[J' "${buf//$'\n'/$'\e[K\n'}"
    read_key 2
    case $KEY in
      UP|k)    sel=$(( (sel + n) % (n + 1) )) ;;
      DOWN|j)  sel=$(( (sel + 1) % (n + 1) )) ;;
      ENTER|RIGHT)
        if (( sel < n )); then
          KIND=disk; TGT=/dev/${D_NAME[sel]}; FMT=raw; ISO=0
          cur_on; target_info; return 0
        fi
        cur_on
        if pick_file; then return 0; fi
        cur_off ;;
      ESC|LEFT) cur_on; return 1 ;;
    esac
    (( sel < n )) && selname=${D_NAME[sel]} || selname=@file
  done
}

# ── Paramètres de la VM ──────────────────────────────────────────────
vm_params() {
  local avail np
  np=$(nproc 2>/dev/null); [[ $np =~ ^[0-9]+$ ]] || np=1
  if [[ $MEM == auto ]]; then
    avail=$(free -m 2>/dev/null | awk '/^Mem:/{print $7}'); [[ $avail =~ ^[0-9]+$ ]] || avail=6144
    RAM_MB=$(( avail - 4096 ))
    (( RAM_MB > 20480 )) && RAM_MB=20480
    (( RAM_MB < 2048 )) && RAM_MB=2048
  else RAM_MB=$MEM; fi
  if [[ $CORES == auto ]]; then NCORES=$np
  else NCORES=$(( CORES > np ? np : CORES )); fi
  KVM_ON=0
  [[ $KVM != off && -e /dev/kvm ]] && KVM_ON=1
}

build_cmd() {
  vm_params
  local machine=q35 base q
  [[ $BUS == ide ]] && machine=pc
  QCMD=(qemu-system-x86_64 -name QEMULIVE -machine "$machine")
  if (( KVM_ON )); then QCMD+=(-accel kvm -cpu host); else QCMD+=(-accel tcg -cpu max); fi
  QCMD+=(-smp "$NCORES" -m "${RAM_MB}M" -rtc base=localtime -vga "$GPU" -display "$DISP")
  QCMD+=(-device qemu-xhci,id=xhcit -device usb-tablet,bus=xhcit.0)

  if [[ $FW == uefi ]]; then
    find_ovmf
    if [[ -n $OVMF_CODE ]]; then
      cp -f -- "$OVMF_VARS" "$WORK/vars.fd" && chmod 644 "$WORK/vars.fd"
      QCMD+=(-drive "if=pflash,format=raw,unit=0,readonly=on,file=${OVMF_CODE//,/,,}"
             -drive "if=pflash,format=raw,unit=1,file=$WORK/vars.fd")
    else
      QCMD+=(-bios "$OVMF_BIOS")
    fi
  fi

  q=${TGT//,/,,}
  if (( ISO )); then
    QCMD+=(-drive "file=$q,media=cdrom,readonly=on,format=raw")
  else
    base="file=$q,format=$FMT"
    [[ $ACCESS == ro ]] && base+=",snapshot=on"
    [[ $KIND == disk && $ACCESS == rw ]] && base+=",cache=none"
    case $BUS in
      ide)    QCMD+=(-drive "$base,if=ide,media=disk") ;;
      sata)   QCMD+=(-drive "$base,if=none,id=d0" -device ide-hd,drive=d0,bus=ide.0,bootindex=0) ;;
      usb)    QCMD+=(-device qemu-xhci,id=xhci -drive "$base,if=none,id=d0"
                     -device usb-storage,drive=d0,bus=xhci.0,bootindex=0,removable=on) ;;
      nvme)   QCMD+=(-drive "$base,if=none,id=d0" -device nvme,drive=d0,serial=qemulive,bootindex=0) ;;
      virtio) QCMD+=(-drive "$base,if=none,id=d0" -device virtio-blk-pci,drive=d0,bootindex=0) ;;
    esac
  fi

  if (( NET )); then QCMD+=(-nic user,model=e1000e); else QCMD+=(-nic none); fi

  NEED_ROOT=0
  if [[ $KIND == disk ]]; then
    [[ -r $TGT ]] || NEED_ROOT=1
    [[ $ACCESS == rw && ! -w $TGT ]] && NEED_ROOT=1
  fi
  if (( KVM_ON )) && ! [[ -r /dev/kvm && -w /dev/kvm ]]; then NEED_ROOT=1; fi
}

# ── Assistant : disque → firmware → réseau → accès → récap ───────────
crumbs() {
  local -a p=()
  (( $1 >= 1 )) && p+=("$TLABEL")
  (( $1 >= 2 )) && p+=("${FW^^}")
  (( $1 >= 3 )) && p+=("réseau $(yn "${NET:-0}")")
  local s="" x
  for x in "${p[@]}"; do s+="${s:+  ${C_LINE}›${C_DIM}  }$x"; done
  printf '  %s%s%s\n\n' "$C_DIM" "$s" "$R"
}

# Codes de retour des étapes : 0 suivant · 1 retour · 2 ignorée · 3 rester
step_fw() {
  local d=0 hint=""
  case $PT in
    gpt) d=1; hint="Table GPT détectée : UEFI conseillé" ;;
    dos) hint="Table MBR détectée : BIOS conseillé" ;;
    *)   hint="Type de table non détecté"; find_ovmf && d=1 ;;
  esac
  [[ -n $FW ]] && { [[ $FW == uefi ]] && d=1 || d=0; }
  hdr; section "◈" "Firmware"; crumbs 1
  say_dim "$hint"; printf '\n'
  menu "$d" "BIOS · SeaBIOS (MBR, mode Legacy)" "UEFI · OVMF (GPT, systèmes récents)"
  (( REPLY_IDX < 0 )) && return 1
  if (( REPLY_IDX == 1 )); then
    if ! find_ovmf; then
      say_err "Firmware UEFI (OVMF) introuvable sur ce système."
      say_dim "Menu Outils → Installer / réparer QEMU + OVMF."
      pause; return 3
    fi
    FW=uefi
  else FW=bios; fi
  return 0
}

step_net() {
  local d=0
  [[ $NET == 0 ]] && d=1
  hdr; section "◈" "Réseau"; crumbs 2
  menu "$d" "Oui · NAT, accès Internet via l'hôte" "Non · aucune carte réseau"
  (( REPLY_IDX < 0 )) && return 1
  (( REPLY_IDX == 0 )) && NET=1 || NET=0
  return 0
}

step_access() {
  if (( ISO || SYSD )); then ACCESS=ro; return 2; fi
  local d=0
  [[ $ACCESS == rw ]] && d=1
  hdr; section "◈" "Accès"; crumbs 3
  menu "$d" "Lecture seule · les écritures sont jetées à l'arrêt" "Lecture-écriture · modifie réellement le disque"
  (( REPLY_IDX < 0 )) && return 1
  (( REPLY_IDX == 0 )) && ACCESS=ro || ACCESS=rw
  return 0
}

recap_card() {
  vm_params
  local fw="BIOS · SeaBIOS" acc ram_note=""
  if [[ $FW == uefi ]]; then
    find_ovmf
    fw="UEFI · ${OVMF_CODE:+${OVMF_CODE##*/}}${OVMF_BIOS:+${OVMF_BIOS##*/}}"
  fi
  if (( ISO )); then acc="${C_OK}Lecture seule · image ISO${C_TXT}"
  elif (( SYSD )); then acc="${C_OK}Lecture seule · disque système, écriture bloquée${C_TXT}"
  elif [[ $ACCESS == rw ]]; then acc="${C_WARN}Lecture-écriture · modifie le disque${C_TXT}"
  else acc="${C_OK}Lecture seule · écritures jetées à l'arrêt${C_TXT}"; fi
  kv "Cible" "$TLABEL"
  [[ $KIND == file ]] && kv "Fichier" "$(trunc "$TGT" $(( COLS - 16 )))"
  kv "Firmware" "$fw"
  kv "Réseau" "$( (( NET )) && echo 'oui · NAT' || echo 'non')"
  kv "Accès" "$acc"
  kv "Machine" "$(( RAM_MB / 1024 )) Go · $NCORES cœurs · $(( ISO )) " >/dev/null
  local mach="$(( RAM_MB / 1024 )) Go · $NCORES cœurs · $BUS · $GPU · $DISP · $( (( KVM_ON )) && echo KVM || echo 'sans KVM (lent)')"
  ((ISO)) && mach="$(( RAM_MB / 1024 )) Go · $NCORES cœurs · lecteur CD · $GPU · $DISP · $( (( KVM_ON )) && echo KVM || echo 'sans KVM (lent)')"
  kv "Machine" "$mach"
  printf '\n'
}

show_cmd() {
  build_cmd
  hdr; section "≡" "Commande QEMU"
  printf '%s' "$C_DIM"
  { (( NEED_ROOT )) && printf 'sudo '; printf '%q ' "${QCMD[@]}"; } | fold -s -w $(( COLS - 6 )) | sed 's/^/    /'
  printf '%s\n' "$R"
  pause
}

unmount_all() {
  local p m S=""; (( EUID != 0 )) && S=sudo
  while read -r p m; do
    [[ -n $m && $m != "[SWAP]" ]] || continue
    step "umount $p"
    $S umount "$p" </dev/null || { say_err "Impossible de démonter $p"; return 1; }
  done < <(lsblk -nrpo PATH,MOUNTPOINT "$TGT" | tac)
  return 0
}

# Vérifications juste avant le lancement
prepare() {
  [[ $KIND == disk ]] || return 0
  if [[ ! -b $TGT ]]; then say_err "$TGT n'existe plus (clé débranchée ?)"; return 1; fi
  local nm; nm=$(count_mounted "$TGT")
  if [[ $ACCESS == rw ]]; then
    say_warn "Lecture-écriture sur $TGT : le système dans la VM écrira pour de vrai sur ce disque."
    say_dim "Une extinction brutale de la VM peut corrompre les données."
    printf '\n'
    ask "Tape OUI pour confirmer :"
    [[ $ANSWER == OUI ]] || { say_dim "Annulé."; return 1; }
    printf '\n'
    if (( nm > 0 )); then unmount_all || return 1; fi
  elif (( nm > 0 )); then
    say_warn "$nm système(s) de fichiers monté(s) sur l'hôte pour $TGT."
    say_dim "En lecture seule rien n'est écrit, mais l'hôte peut modifier le disque pendant que la VM le lit."
    printf '\n'
    menu 0 "Continuer en lecture seule" "Démonter d'abord" "Annuler"
    case $REPLY_IDX in 0) ;; 1) unmount_all || return 1 ;; *) return 1 ;; esac
  fi
  return 0
}

launch_vm() {
  local -a run envv=(); local v rc
  hdr; section "▶" "Lancement"
  prepare || { pause; return 1; }
  build_cmd
  run=("${QCMD[@]}")
  if (( NEED_ROOT && EUID != 0 )); then
    if ! have sudo; then say_err "sudo est nécessaire (accès au disque ou à /dev/kvm)."; pause; return 1; fi
    for v in DISPLAY XAUTHORITY WAYLAND_DISPLAY; do [[ -n ${!v:-} ]] && envv+=("$v=${!v}"); done
    envv+=("XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}")
    run=(sudo env "${envv[@]}" "${QCMD[@]}")
    if have xhost; then xhost +SI:localuser:root >/dev/null 2>&1 && XH=1; fi
    say_dim "Droits root nécessaires : sudo va demander le mot de passe."
  fi
  L_KIND=$KIND; L_TGT=$TGT; L_FW=$FW; L_NET=$NET; L_ACC=$ACCESS; L_FMT=$FMT; L_ISO=$ISO
  save_config
  say_dim "Fenêtre QEMU en cours · Ctrl+Alt+G libère la souris · fermer la fenêtre arrête la VM."
  printf '\n'; cur_on
  trap : INT
  "${run[@]}"; rc=$?
  trap 'exit 130' INT
  if (( XH )); then xhost -SI:localuser:root >/dev/null 2>&1; XH=0; fi
  stty sane 2>/dev/null
  printf '\n'
  if (( rc == 0 )); then say_ok "VM arrêtée."; else say_warn "QEMU s'est terminé avec le code $rc."; fi
  [[ $ACCESS == ro && $KIND == disk ]] && say_dim "Mode lecture seule : rien n'a été écrit sur $TGT."
  pause
  return 0
}

step_recap() {
  while :; do
    hdr; section "▶" "Récapitulatif"
    recap_card
    menu 0 "Lancer la VM" "Voir la commande QEMU" "Retour"
    case $REPLY_IDX in
      0) launch_vm && return 0 ;;
      1) show_cmd ;;
      *) return 1 ;;
    esac
  done
}

wizard() {
  local step=${1:-0} dir=1 rc=0
  while :; do
    case $step in
      0) pick_target; rc=$? ;;
      1) step_fw; rc=$? ;;
      2) step_net; rc=$? ;;
      3) step_access; rc=$? ;;
      4) step_recap; rc=$?; (( rc == 0 )) && return 0 ;;
    esac
    case $rc in
      0) step=$(( step + 1 )); dir=1 ;;
      1) step=$(( step - 1 )); dir=-1 ;;
      2) step=$(( step + dir )) ;;
    esac
    (( step < 0 )) && return 0
  done
}

start_new() {
  hdr
  have qemu-system-x86_64 || { section "▶" "Démarrer une VM live"; ensure_qemu || return; }
  KIND=""; TGT=""; TLABEL=""; PT=""; SYSD=0; FMT=raw; ISO=0
  FW=""; NET=""; ACCESS=""
  wizard 0
}

start_again() {
  have qemu-system-x86_64 || { hdr; section "▶" "Relancer"; ensure_qemu || return; }
  KIND=$L_KIND; TGT=$L_TGT; FW=$L_FW; NET=$L_NET; ACCESS=$L_ACC; FMT=$L_FMT; ISO=$L_ISO
  if [[ $KIND == disk ]]; then
    if [[ ! -b $TGT ]]; then hdr; say_err "$TGT n'est pas branché."; pause; return; fi
    target_info
  else
    if [[ ! -f $TGT ]]; then hdr; say_err "Fichier introuvable : $TGT"; pause; return; fi
    TLABEL=${TGT##*/}; SYSD=0; PT=""
  fi
  wizard 4
}

# ── Écrans secondaires ───────────────────────────────────────────────
settings() {
  local sel=0 l0 l1 l2 l3 l4 l5
  while :; do
    hdr; section "✦" "Réglages"
    printf -v l0 '%-20s%s' "Mémoire" "$([[ $MEM == auto ]] && echo auto || echo "$(( MEM / 1024 )) Go")"
    printf -v l1 '%-20s%s' "Cœurs" "$CORES"
    printf -v l2 '%-20s%s' "Bus du disque" "$(case $BUS in sata) echo 'SATA (AHCI)' ;; ide) echo 'IDE (anciens systèmes)' ;; usb) echo 'Clé USB' ;; nvme) echo NVMe ;; virtio) echo 'VirtIO (pilotes requis)' ;; esac)"
    printf -v l3 '%-20s%s' "Carte graphique" "$(case $GPU in virtio) echo VirtIO ;; std) echo 'VGA standard (le plus compatible)' ;; vmware) echo VMware ;; esac)"
    printf -v l4 '%-20s%s' "Fenêtre" "$DISP"
    printf -v l5 '%-20s%s' "KVM" "$([[ $KVM == auto ]] && echo 'auto' || echo 'désactivé')"
    menu "$sel" "$l0" "$l1" "$l2" "$l3" "$l4" "$l5" "Retour"
    (( REPLY_IDX < 0 || REPLY_IDX == 6 )) && return
    sel=$REPLY_IDX
    case $sel in
      0) cycle MEM auto 2048 4096 8192 16384 32768 ;;
      1) cycle CORES auto 1 2 4 8 16 ;;
      2) cycle BUS sata ide usb nvme virtio ;;
      3) cycle GPU virtio std vmware ;;
      4) cycle DISP gtk sdl ;;
      5) cycle KVM auto off ;;
    esac
    save_config
  done
}

tl() { # nom, ok (0/1), détail
  if (( $2 )); then printf '  %s●%s %-10s %s%s%s\n' "$C_OK" "$R" "$1" "$C_DIM" "$3" "$R"
  else printf '  %s●%s %-10s %s%s%s\n' "$C_ERR" "$R" "$1" "$C_DIM" "${3:-manquant}" "$R"; fi
}

tools_menu() {
  local v k
  while :; do
    hdr; section "⟳" "Outils"
    if have qemu-system-x86_64; then v=$(qemu-system-x86_64 --version 2>/dev/null | awk 'NR==1{print $4}'); tl qemu 1 "${v:-installé}"
    else tl qemu 0; fi
    if find_ovmf; then tl ovmf 1 "${OVMF_CODE:-$OVMF_BIOS}"; else tl ovmf 0; fi
    if [[ -e /dev/kvm ]]; then
      if [[ -r /dev/kvm && -w /dev/kvm ]]; then k="accessible"; else k="présent · accès via sudo"; fi
      tl kvm 1 "$k"
    else tl kvm 0 "absent · virtualisation désactivée dans le BIOS ?"; fi
    have lsblk && tl lsblk 1 "" || tl lsblk 0
    have xhost && tl xhost 1 "" || tl xhost 0 "manquant · fenêtre via sudo impossible sur certains bureaux"
    have sudo  && tl sudo 1 "" || tl sudo 0
    printf '\n'
    menu 0 "Installer / réparer QEMU + OVMF" "Retour"
    (( REPLY_IDX == 0 )) || return
    printf '\n'; pkg_install_qemu; pause
  done
}

# ── Démarrage ────────────────────────────────────────────────────────
cleanup() {
  (( XH )) && xhost -SI:localuser:root >/dev/null 2>&1
  stty echo 2>/dev/null; cur_on; printf '%s' "$R"
  [[ -n $WORK && $WORK == /tmp/qemulive.* && -d $WORK ]] && rm -rf -- "$WORK"
}

usage() {
  cat <<EOF
QEMULIVE v$VERSION — Linux
  ./QEMULIVE.sh     interface interactive
EOF
}

main() {
  [[ -t 0 && -t 1 ]] || { echo "QEMULIVE doit être lancé dans un terminal."; exit 1; }
  have lsblk || { echo "lsblk est requis (paquet util-linux)."; exit 1; }
  WORK=$(mktemp -d /tmp/qemulive.XXXXXX) || exit 1
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  first_check
  local sel=0 i
  local -a lab act
  while :; do
    lab=("▶  Démarrer une VM live"); act=(start)
    if [[ -n $L_TGT ]]; then
      lab+=("↻  Relancer · ${L_TGT##*/} · ${L_FW^^} · $([[ $L_ACC == rw ]] && echo 'écriture' || echo 'lecture seule')")
      act+=(again)
    fi
    lab+=("✦  Réglages" "⟳  Outils" "×  Quitter"); act+=(settings tools quit)
    hdr; printf '\n'
    menu "$sel" "${lab[@]}"
    (( REPLY_IDX >= 0 )) && sel=$REPLY_IDX
    (( REPLY_IDX < 0 )) && continue
    case ${act[REPLY_IDX]} in
      start)start_new ;;
      again)    start_again ;;
      settings) settings ;;
      tools)    tools_menu ;;
      quit)     break ;;
    esac
  done
  printf '\e[H\e[2J\n  %s◆ À bientôt.%s\n\n' "$C_ACC" "$R"
}

load_config
case "${1:-}" in
  -h|--help) usage; exit 0 ;;
esac
main "$@"
