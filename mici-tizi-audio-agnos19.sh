#!/bin/bash
set -euo pipefail

if [ "$EUID" -ne 0 ]; then
  echo "Please run with sudo."
  exit 1
fi

root_options=$(findmnt -n -o OPTIONS /)
case ",$root_options," in
  *,ro,*)
    mount -o remount,rw /
    trap 'sync; mount -o remount,ro /' EXIT
    ;;
esac

/usr/local/venv/bin/python - <<'PY'
from pathlib import Path
import re
import shutil
import subprocess
from tempfile import TemporaryDirectory

def install(path, updated):
  if path.read_text() == updated:
    print(f'Already configured: {path}')
    return
  backup = path.with_name(path.name + '.tizi-audio.bak')
  if not backup.exists():
    shutil.copy2(path, backup)
  with TemporaryDirectory(dir=path.parent) as tmpdir:
    candidate = Path(tmpdir) / path.name
    shutil.copy2(path, candidate)
    candidate.write_text(updated)
    candidate.replace(path)
  print(f'Updated: {path}; backup: {backup}')

# AGNOS 20.8 initializes audio in boot.sh.
if Path('/VERSION').read_text().strip() == '20.8':
  model = Path('/sys/firmware/devicetree/base/model').read_text().strip('\0')
  if model != 'comma mici':
    raise SystemExit('This audio adaptation requires a mici device.')

  boot = Path('/usr/comma/boot.sh')
  boot_text = boot.read_text()
  old_wait = '''  echo 1 > /sys/kernel/boot_adsp/boot

  # the card registers long before the ADSP is up. it says ONLINE from then on, so only the ADSP's own state says it's up
'''
  new_wait = '''  echo 1 > /sys/kernel/boot_adsp/boot
  wait_subsys adsp

'''
  old_capture = '''    amixer -D hw:0 -q cset "name='MultiMedia1 Mixer SEC_MI2S_TX'" 1
'''
  new_capture = '''    amixer -D hw:0 -q cset "name='MultiMedia1 Mixer SEC_MI2S_TX'" 0
    amixer -D hw:0 -q cset "name='MultiMedia1 Mixer TERT_MI2S_TX'" 1
    amixer -D hw:0 -q cset "name='TERT_MI2S_TX Channels'" Two
'''
  old_amp = '''  # mici has no amp config, and starting Python to find that out is most of this job
  grep -q mici /sys/firmware/devicetree/base/model || /usr/local/venv/bin/python /usr/comma/sound/amplifier.py

  # sound is ready, let clients in. opening a PCM before the ADSP is up floods the console with errors
  wait_subsys adsp
'''
  new_amp = '''  if grep -q mici /sys/firmware/devicetree/base/model; then
    /usr/local/venv/bin/python -c 'import sys; sys.path.insert(0, "/usr/comma/sound"); from amplifier import Amplifier; sys.exit(0 if Amplifier().initialize_configuration("tizi") else 1)'
  else
    /usr/local/venv/bin/python /usr/comma/sound/amplifier.py
  fi

'''
  for old, new in ((old_wait, new_wait), (old_capture, new_capture), (old_amp, new_amp)):
    if boot_text.count(old) == 1:
      boot_text = boot_text.replace(old, new, 1)
    elif boot_text.count(new) != 1:
      raise SystemExit('Unrecognized boot.sh; no files changed.')
  subprocess.run(['bash', '-n'], input=boot_text, text=True, check=True)
  install(boot, boot_text)
  raise SystemExit(0)

sound = Path('/usr/comma/sound/sound_init.sh')
amplifier = Path('/usr/comma/sound/amplifier.py')
sound_text = sound.read_text()
amplifier_text = amplifier.read_text()

old_route = '''if grep -q mici /sys/firmware/devicetree/base/model; then
  /usr/comma/sound/tinymix set "MultiMedia1 Mixer SEC_MI2S_TX" 1
else
  /usr/comma/sound/tinymix set "MultiMedia1 Mixer TERT_MI2S_TX" 1
  /usr/comma/sound/tinymix set "TERT_MI2S_TX Channels" Two
fi'''
new_route = '''/usr/comma/sound/tinymix set "MultiMedia1 Mixer TERT_MI2S_TX" 1
/usr/comma/sound/tinymix set "TERT_MI2S_TX Channels" Two'''
if sound_text.count(old_route) == 1:
  sound_text = sound_text.replace(old_route, new_route, 1)
elif new_route not in sound_text or 'MultiMedia1 Mixer SEC_MI2S_TX' in sound_text:
  raise SystemExit('Unrecognized sound_init.sh; no files changed.')

model_pattern = r"(?m)^([ \t]*)model = model\.split\('comma '\)\[-1\]$"
matches = list(re.finditer(model_pattern, amplifier_text))
if len(matches) != 1:
  raise SystemExit('Unrecognized amplifier.py; no files changed.')
match = matches[0]
model_alias = match.group(1) + 'model = "tizi" if model == "mici" else model'
if amplifier_text[match.end():].splitlines()[1:2] != [model_alias]:
  amplifier_text = amplifier_text[:match.end()] + '\n' + model_alias + amplifier_text[match.end():]
compile(amplifier_text, str(amplifier), 'exec')

install(sound, sound_text)
install(amplifier, amplifier_text)
PY
echo 'Audio configuration installed. Reboot the device to apply it.'
