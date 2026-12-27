#!/usr/bin/env bash
# Runs on the Proxmox host, sent by scripts/vm.sh. Settings that it needs: VM BRIDGE VLAN STORAGE.
#   check | download | create | state | finish | undo | snapshot | rollback | start | stop
# For create, the first line of the input is the password of the Administrator.
command -v qm >/dev/null || { echo "FAIL this is not a Proxmox host"; exit 1; }
V=${VM:?}; NAME=dc01; D=/var/lib/vz/template/iso; WIN=windows-server-2025-eval-26100.32230.iso; VIO=virtio-win-0.1.302.iso; ANS=winlab-answers.iso
WURL='https://go.microsoft.com/fwlink/?linkid=2345730&clcid=0x409&culture=en-us&country=us'; WSUM=7b052573ba7894c9924e3e87ba732ccd354d18cb75a883efa9b900ea125bfd51
VURL=https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/virtio-win-0.1.302-1/$VIO; VSUM=303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d
ours() { [ "$(qm config "$V" 2>/dev/null | sed -n 's/^name: //p')" = "$NAME" ] && qm config "$V" | grep -q '^tags:.*winlab'; }
avail() { free -m | awk '/^Mem/ {print $7}'; }
killme() { local p; p=$(cat "/var/run/qemu-server/$V.pid" 2>/dev/null) && echo 500 > "/proc/$p/oom_score_adj" && echo "PASS if memory ever runs out, this VM stops first and the others stay"; }
case "$1" in
check)
  [ -e "/etc/pve/qemu-server/$V.conf" ] || [ -e "/etc/pve/lxc/$V.conf" ] && { echo "FAIL VM $V already exists. To start again: undo"; exit 1; }
  echo "PASS VM number $V is free"
  a=$(avail); [ "$a" -ge 5000 ] && echo "PASS enough memory available ($a MB, needs 5000)" || echo "FAIL only $a MB of memory is available, 5000 is needed"
  b=$(df -Pm $D | awk 'NR == 2 {print $4}'); need=20000; [ -s $D/$WIN ] && need=5000; [ "$b" -ge $need ] && echo "PASS enough space for the installation files ($((b / 1024)) GB free)" || echo "FAIL not enough space on local"
  l=$(pvesm status --storage "$STORAGE" | awk 'NR == 2 {print int($6 / 1048576)}'); [ "$l" -ge 120 ] && echo "PASS enough space for the disk ($l GB free)" || echo "FAIL not enough space on $STORAGE"
  for x in genisoimage curl sha256sum; do command -v $x >/dev/null || echo "FAIL $x is missing on this host"; done
  grep -qE "bridge=$BRIDGE.*tag=$VLAN([^0-9]|$)" /etc/pve/qemu-server/*.conf && echo "FAIL another VM uses the Windows zone" || echo "PASS the Windows zone is empty";;
download)
  get() {  # file, address, checksum, name
    [ -s "$D/$1" ] && { echo "PASS $4 is already there"; return; }
    [ -s "$D/$1.part" ] && [ "$(sha256sum < "$D/$1.part" | cut -d' ' -f1)" = "$3" ] || {
      curl -fsSL -C - --proto '=https' --proto-redir '=https' --retry 5 -o "$D/$1.part" "$2" & c=$!
      while kill -0 $c 2>/dev/null; do for _ in 1 2 3 4 5 6; do kill -0 $c 2>/dev/null && sleep 5; done; echo "INFO $4: $(($(stat -c %s "$D/$1.part" 2>/dev/null || echo 0) / 1048576)) MB"; done
      wait $c || { echo "FAIL the download of $4 stopped. Run the same command again, it continues"; exit 1; }; }
    s=$(sha256sum < "$D/$1.part" | cut -d' ' -f1)
    [ "$s" = "$3" ] || { echo "FAIL $4 has another checksum than expected, it is removed and not used: $s"; rm -f "$D/$1.part"; exit 1; }
    mv "$D/$1.part" "$D/$1"; echo "PASS $4 is downloaded and has the expected checksum"
  }
  get $VIO "$VURL" $VSUM "the driver disk"; get $WIN "$WURL" $WSUM "Windows Server 2025";;
create)
  S=$2; read -r PW; umask 077; W=$(mktemp -d); trap 'umount "$W/v" 2>/dev/null; rm -rf --one-file-system "$W"; case "$S" in /tmp/winlab.*) rm -rf "$S";; esac' EXIT
  [ -e "/etc/pve/qemu-server/$V.conf" ] && { echo "FAIL VM $V already exists"; exit 1; }
  [ ${#PW} -ge 20 ] || { echo "FAIL no password was received"; exit 1; }
  mkdir "$W/v" "$W/cd" && mount -o loop,ro $D/$VIO "$W/v" || { echo "FAIL the driver disk cannot be opened"; exit 1; }
  cp -r "$S/winlab" "$W/cd/" && mkdir -p "$W/cd/winlab/drivers" "$W/cd/\$WinPEDriver\$" &&
    for x in vioscsi NetKVM; do cp -r "$W/v/$x/2k25/amd64" "$W/cd/\$WinPEDriver\$/$x" || exit 1; done &&
    cp -r "$W/v/vioserial/2k25/amd64" "$W/cd/winlab/drivers/vioserial" &&
    cp "$W/v/guest-agent/qemu-ga-x86_64.msi" "$W/cd/winlab/" || { echo "FAIL the drivers could not be collected"; exit 1; }
  PW=$PW python3 -c 'import os, sys, xml.sax.saxutils as x; s = open(sys.argv[1]).read(); assert s.count("@PASSWORD@") == 2; h, t = s.rsplit("@PASSWORD@", 1); open(sys.argv[2], "w").write(h.replace("@PASSWORD@", "The password") + x.escape(os.environ["PW"]) + t)' "$S/autounattend.xml" "$W/cd/autounattend.xml" || { echo "FAIL the answer file could not be made"; exit 1; }
  genisoimage -quiet -J -joliet-long -r -V WINLAB -o $D/$ANS "$W/cd" 2>/dev/null && chmod 600 $D/$ANS && echo "PASS the answer disk is made (only root can read it, it is deleted afterwards)" || { echo "FAIL the answer disk could not be made"; exit 1; }
  efi=$STORAGE:1,efitype=4m,pre-enrolled-keys=1; qm help create 2>/dev/null | tr -d '\n ' | grep -qE 'ms-cert=<[^>]*2023' && efi=$efi,ms-cert=2023
  qm create "$V" --name $NAME --tags winlab --description 'Windows Server 2025 lab, evaluation. Built from code. Not started automatically.' \
    --ostype win11 --machine q35 --bios ovmf --efidisk0 $efi --tpmstate0 $STORAGE:1,version=v2.0 \
    --cpu x86-64-v3 --sockets 1 --cores 2 --memory 4096 --balloon 0 --agent enabled=1 --onboot 0 --vga std --tablet 1 \
    --scsihw virtio-scsi-single --scsi0 $STORAGE:64,discard=on,iothread=1,ssd=1 \
    --ide2 local:iso/$WIN,media=cdrom --ide0 local:iso/$ANS,media=cdrom \
    --net0 virtio,bridge=$BRIDGE,tag=$VLAN --boot 'order=scsi0;ide2' >/dev/null 2>"$W/err" || { echo "FAIL the VM could not be made: $(tail -n 1 "$W/err")"; rm -f $D/$ANS; exit 1; }
  echo "PASS VM $V ($NAME) is made: 4 GB, 2 processors, 64 GB, Secure Boot, TPM, only in the Windows zone"
  qm start "$V" >/dev/null 2>"$W/err" || { echo "FAIL the VM does not start: $(tail -n 1 "$W/err")"; exit 1; }
  killme
  for _ in $(seq 40); do qm sendkey "$V" spc >/dev/null 2>&1; sleep 1; done
  sleep 20; qm status "$V" | grep -q running && echo "PASS the VM runs, Windows Setup has started" || echo "FAIL the VM stopped";;
state)
  ours || { echo "STATE none"; exit; }
  qm status "$V" | grep -q running || { echo "STATE off"; exit; }
  qm agent "$V" ping >/dev/null 2>&1 || { echo "STATE busy"; exit; }
  r=$(qm guest exec "$V" --timeout 20 -- cmd.exe /c type 'C:\winlab\result.txt' 2>/dev/null | python3 -c 'import json, sys; print(json.load(sys.stdin).get("out-data", ""))' 2>/dev/null | tr -d '\r')
  grep -q '^END' <<< "$r" && { echo "STATE done"; grep -E '^(PASS|FAIL)' <<< "$r"; } || echo "STATE busy";;
finish)
  ours || exit 1
  qm shutdown "$V" --timeout 300 >/dev/null 2>&1 || { echo "FAIL Windows did not switch off within 5 minutes"; exit 1; }
  qm set "$V" --delete ide0,ide2 --boot order=scsi0 >/dev/null 2>&1 && rm -f $D/$ANS && [ ! -e $D/$ANS ] && echo "PASS the answer disk with the password is deleted" || echo "FAIL the answer disk could not be deleted: $D/$ANS"
  qm start "$V" >/dev/null 2>&1 && echo "PASS restarted without installation disks" || echo "FAIL the VM does not start"; killme
  qm config "$V" | grep -q 'secureboot\|pre-enrolled-keys=1' && echo "PASS Secure Boot keys are present";;
clean) ours && qm config "$V" | grep -q "$ANS" && { qm set "$V" --ide0 none,media=cdrom >/dev/null 2>&1; }; rm -f $D/$ANS; [ -e $D/$ANS ] && echo "FAIL $D/$ANS still exists" || echo "PASS the answer disk is deleted";;
undo)
  if [ -e "/etc/pve/qemu-server/$V.conf" ]; then
    ours || { echo "FAIL VM $V is not the Windows lab, nothing was done"; exit 1; }
    qm stop "$V" --timeout 60 >/dev/null 2>&1; qm destroy "$V" --purge 1 --destroy-unreferenced-disks 0 >/dev/null 2>&1 && echo "PASS VM $V is removed" || echo "FAIL VM $V could not be removed"
  else echo "PASS there is no VM $V"; fi
  rm -f $D/$ANS; echo "PASS the answer disk is gone. The two downloaded files stay for a next try";;
snapshot)
  ours || { echo "FAIL there is no Windows lab VM"; exit 1; }
  qm status "$V" | grep -q running || { echo "FAIL the VM does not run. Start it with: scripts/vm.sh start"; exit 1; }
  SN=${2:?}; qm listsnapshot "$V" | grep -qw "$SN" && { echo "PASS the snapshot $SN is still there"; echo END; exit; }
  f=$(lvs --noheadings -o data_percent,metadata_percent 2>/dev/null | awk '$1 >= 75 || $2 >= 75 {f = 1} END {print f ? "full" : "ok"}'); [ "$f" = ok ] || { echo "FAIL the storage is too full for a snapshot"; exit 1; }
  qm snapshot "$V" "$SN" --description 'Windows lab, made by windows-platform-lab' >/dev/null 2>&1 && { echo "PASS snapshot made: $SN"; echo "INFO snapshots of this VM: $(qm listsnapshot "$V" | grep -oE "before_[a-z0-9_]+" | sort -u | tr "\n" " ")"; } || { echo "FAIL the snapshot could not be made"; exit 1; };;
rollback)
  SN=${2:?}; ours && qm listsnapshot "$V" | grep -qw "$SN" || { echo "FAIL there is no snapshot to go back to"; exit 1; }
  qm stop "$V" --timeout 60 >/dev/null 2>&1; r=$(qm rollback "$V" "$SN" 2>&1) || { echo "FAIL Proxmox refuses to go back: $(tail -1 <<< "$r" | cut -c1-200)"; qm start "$V" >/dev/null 2>&1 && echo "INFO Windows is started again as it was"; exit 1; }
  qm start "$V" >/dev/null 2>&1; qm status "$V" | grep -q running && echo "PASS Windows is back as in the snapshot $SN" || { echo "FAIL going back did not work"; exit 1; }
  killme;;
start)
  ours || { echo "FAIL there is no Windows lab VM"; exit 1; }
  if qm status "$V" | grep -q running; then echo "PASS it runs already"; else
    a=$(avail); [ "$a" -ge 4700 ] || { echo "FAIL only $a MB of memory is available, not started"; exit 1; }
    qm start "$V" >/dev/null 2>&1 && echo "PASS started" || { echo "FAIL it does not start"; exit 1; }; fi
  killme;;
stop) ours || { echo "FAIL there is no Windows lab VM"; exit 1; }; qm shutdown "$V" --timeout 300 >/dev/null 2>&1; qm status "$V" | grep -q stopped && echo "PASS switched off" || echo "FAIL it still runs";;
esac
echo END
