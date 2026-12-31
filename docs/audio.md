# Nintendo Switch V1 audio routing research (Armada vs Switchroot)

Research-only document, created 2026-12-30. No build scripts, rootfs files or
images were changed. Every URL, ref, license and SHA256 below was verified
against the primary source; unverified items are explicitly marked
`UNVERIFIED`.

Observed on our V1 rootfs: ALSA exposes the card **"Nintendo Switch"**
(`tegra-ape`, codec on I2C1 `0x1c`) and **`tegra-hda`** (dock HDMI/DP).

## 1. Hardware and kernel driver identity

| Item | Verified fact | Primary source |
| --- | --- | --- |
| Codec | **Realtek ALC5639** at I2C1 `0x1c`, `compatible = "realtek,rt5639"`, handled by upstream `sound/soc/codecs/rt5640.c` | Armada Linux-NX `arch/arm64/boot/dts/nvidia/tegra210-nx.dtsi:596-620`; Switchroot `kernel-dts/nx-platforms/tegra210-odin-common.dtsi:712-724` |
| Control prefix | `sound-name-prefix = "x"` → ALSA controls named `x Speaker Playback Volume`, `x HP Playback Volume`, … | Armada `tegra210-nx.dtsi:615`; Switchroot UCM2 |
| Mainline SoC card | `nvidia,tegra210-audio-graph-card` (`sound/soc/tegra/tegra_audio_graph_card.c`), `card->driver_name = "tegra-ape"`, AHUB path `ADMAIF1 Mux` ↔ `I2S1 Mux` ↔ `rt5640-aif1` | Linux-NX `07e0c419b`; upstream Linux v6.18 |
| L4T SoC card | `tegrasndt210ref` (`nvidia,tegra-audio-t210ref-mobile-rt5640`), same `x`-prefixed controls | Switchroot `tegra210-odin-common.dtsi`, UCM1/UCM2 |
| Dock audio | `hda@70030000`, `compatible = "nvidia,tegra210-hda", "nvidia,tegra30-hda"` → `sound/hda/controllers/tegra.c`, ALSA card `tegra-hda`, HDMI/DP jack polling every 5 s | Linux-NX `tegra210.dtsi:1125`, `tegra210-nx.dtsi:541`, `nintendo_switch_defconfig` (`CONFIG_SND_HDA_TEGRA=y`, `CONFIG_SND_HDA_CODEC_HDMI=y`) |
| Ruled out | `max98357a` is a different Maxim I2S amp (`maxim,max98357a`); no upstream `alc5640` driver exists | `torvalds/linux` v6.18 `sound/soc/codecs/max98357a.c`, `rt5640.c` (`{ .compatible = "realtek,rt5639", }`, line 3009) |
| Built-in microphone | **None.** Only a 3.5 mm TRRS headset jack provides mic input (Switchroot L4T implements it; Armada exposes no capture device) | Armada `Nintendo-Switch-HiFi.conf` lines 1–2; Switchroot `switch-alsa-ucm2/HiFi.conf` |

## 2. Armada (`ETCHDEV/armada`)

Ref: tag `switch-2026.12.08` = commit
`a653d93cd902090381d37273bd431bf280efc00b`, branch `nintendo-switch`
(`https://github.com/ETCHDEV/armada`). Kernel: Linux-NX `nx/v7.4` pinned to
`07e0c419b9f53fd74c82cf918dab939e45484f73`; V1 DTB `tegra210-odin.dts`
(includes `tegra210-nx.dtsi`). `nintendo_switch_defconfig` enables
`CONFIG_SND_SOC_TEGRA_AUDIO_GRAPH_CARD=y`, `CONFIG_SND_SOC_TEGRA_RT5640=y`,
`CONFIG_SND_AUDIO_GRAPH_CARD=y`, `CONFIG_SND_HDA_TEGRA=y`.

### 2.1 ALSA UCM2 — the only Switch audio config in Armada

Discovery chain (UCM2 lookup `ucm2/conf.d/${CardDriver}/${CardLongName}.conf`,
`https://github.com/alsa-project/alsa-ucm-conf/blob/master/ucm2/ucm.conf`,
`${CardDriver}` = `tegra-ape`, `${CardLongName}` = `"Nintendo Switch"`):

- `devices/nintendo-switch/system_files/usr/share/alsa/ucm2/conf.d/tegra-ape/Nintendo Switch.conf`
  and `Nintendo Switch APE.conf` → symlink `../../Tegra/rt5640/Nintendo-Switch.conf`
- `.../Tegra/rt5640/Nintendo-Switch.conf` (`Syntax 4`, `SectionUseCase."HiFi"`
  → `File "/Tegra/rt5640/Nintendo-Switch-HiFi.conf"`)
- `.../Tegra/rt5640/Nintendo-Switch-HiFi.conf` — verb + `Speaker` + `Headphones`

Because of the `x ` control prefix, Armada writes out every control instead of
using the shared upstream `/codecs/rt5640` snippets (comment: *"one missing
control fails the whole verb"*). Key `SectionVerb` sequence:

```ini
EnableSequence [
	cset "name='I2S1 Mux' ADMAIF1"
	cset "name='ADMAIF1 Mux' I2S1"
	cset "name='x DAC MIXL INF1 Switch' on"
	cset "name='x DAC MIXR INF1 Switch' on"
	cset "name='x Stereo DAC MIXL DAC L1 Switch' on"
	cset "name='x Stereo DAC MIXR DAC R1 Switch' on"
	cset "name='x SPK MIXL DAC L1 Switch' on"
	cset "name='x SPK MIXR DAC R1 Switch' on"
	cset "name='x OUT MIXL DAC L1 Switch' on"
	cset "name='x OUT MIXR DAC L1 Switch' on"
	cset "name='x Speaker L Playback Switch' off"
	cset "name='x Speaker R Playback Switch' off"
	cset "name='x HP L Playback Switch' off"
	cset "name='x HP R Playback Switch' off"
	cset "name='x Speaker Playback Volume' 35"
	cset "name='x HP Playback Volume' 29"
]
DisableSequence [
	cset "name='ADMAIF1 Mux' None"
	cset "name='I2S1 Mux' None"
]
```

- `SectionDevice."Speaker"`: `PlaybackPriority 200`,
  `PlaybackPCM "hw:${CardId}"`, `PlaybackMixerElem "x Speaker"`,
  `PlaybackVolume "x Speaker Playback Volume"`, `PlaybackMasterElem "x DAC1"`;
  enables `x SPOL MIX SPKVOL L Switch`, `x SPOR MIX SPKVOL R Switch`,
  `x Speaker Channel Switch`, `x Speaker L/R Playback Switch`.
  `ConflictingDevice [ "Headphones" ]`.
- `SectionDevice."Headphones"`: `PlaybackPriority 100`,
  `PlaybackMixerElem "x HP"`, `PlaybackVolume "x HP Playback Volume"`,
  `PlaybackMasterElem "x DAC1"`; enables `x HPO MIX HPVOL Switch`,
  `x HP Channel Switch`, `x HP L/R Playback Switch`.
  `ConflictingDevice [ "Speaker" ]`.
- **No `JackControl`, `CapturePCM`, `HeadsetMic`, `SectionModifier` or
  `I2S1 Sample Rate`.** Routing is manual: the user picks `Speaker` or
  `Headphones`; no automatic jack switching and no microphone capture.

### 2.2 WirePlumber, init scripts, jack detection

- **No Switch-specific WirePlumber/PipeWire rules.** Only rules for other
  devices (`51-ayn-thor-lite`, `52-ayaneo-pocket-micro2`,
  `52-mangmi-pocket-max-headphones.conf`, `99-armada-buffers.conf`).
- **No `/etc/asound.conf`, `asound.state`, `alsactl restore` service or udev
  audio rule** for the Switch. `HOW-IT-WORKS.md:67` lists
  `usr/share/alsa/ucm2/Tegra/rt5640/` for audio.
- Armada's `tegra210-nx.dtsi` `sound` node declares
  `widgets = "Microphone", "x Mic Jack", "Headphone", "x Headphone Jack", "Speaker", "x Int Spk"`
  and a `routing` list (lines 957–977) but **no `hp-det`/`mic-det` GPIOs**.
  `graph_util_card_probe()` in Linux-NX `sound/soc/generic/simple-card-utils.c`
  creates jack devices only when `gpiod_get_optional(..., "hp-det"/"mic-det")`
  succeeds, so no kernel jack input / UCM `JackControl` exists.
- `KNOWN-ISSUES.md` states V1/V2/Lite are **untested** and explicitly lists
  **"audio routing"** under "Not yet verified on V1, V2 and Lite"; docked TV
  output is also not set up.

### 2.3 License and SHA256 (Armada)

Armada-written files: **GPL-2.0-or-later** (`LICENSE.md`,
`https://www.gnu.org/licenses/old-licenses/gpl-2.0.txt`); audio profiles
adapted from ROCKNIX with upstream licenses retained; build tooling from
Universal Blue/Bazzite (Apache-2.0). Upstream `rt5640.c` in Linux-NX is
GPL-2.0 with no Switch-specific EQ or class-D amp tuning.

| File (relative to repo root) | SHA256 |
| --- | --- |
| `devices/nintendo-switch/system_files/usr/share/alsa/ucm2/Tegra/rt5640/Nintendo-Switch.conf` | `d97640ddcf998e2a380c81bd31d5d991708493941cb096ad532f3ead3da25652` |
| `devices/nintendo-switch/system_files/usr/share/alsa/ucm2/Tegra/rt5640/Nintendo-Switch-HiFi.conf` | `4e8554cac26c08065081756552a69144b01a7d41ea3de208d50437eb4dee21f8` |
| `.../ucm2/conf.d/tegra-ape/Nintendo Switch.conf` (symlink blob, same for `Nintendo Switch APE.conf`) | `708c01509d3d1c913e24bde7ccfbd4c5fc49f7f447adf79e83832d2dae03efed` |
| `devices/nintendo-switch/HOW-IT-WORKS.md` | `9bcfeaf2e00ae4b0d6496594a3c7aef4df54e08d30f6c2ae52bf9f0a9e0b7b5e` |
| `devices/nintendo-switch/KNOWN-ISSUES.md` | `2f283176d4da87386bbc2fce13fe0ba994812dcb8b7e26229bdc76978c3898d6` |
| `LICENSE.md` | `334de5b799cb2aefec9d9da13bb8ceeb17fde1729d6d747db77f4b481b0e34b3` |
| `devices/nintendo-switch/kernel/build-kernel.sh` | `d1626fd7921217c99b139871157b2c1701060c7e9d74e862a08cba6c5fd23442` |
| `devices/nintendo-switch/kernel/PATCHES.md` | `e0acdcdc9c297d4a61d77de2e9726e23ed3eeb46de9d17f83b4ee0ad4e5dfec7` |

## 3. Switchroot / L4T and L4S (PipeWire)

Switchroot's primary sources are on GitLab (`gitlab.com/switchroot/*`,
`gitlab.com/l4t-community/*`); `github.com/Switchroot/switchroot` is empty.

### 3.1 UCM2 + UCM1 configs with jack detection and headset mic

Primary repo: `https://gitlab.com/switchroot/switch-l4t-configs` @
`bead5330ef2ae2e37d9f321bf6063cee8f2082f5` ("alsa: update ucm v2 profile",
CTCaer, 2022-06-02), **license Unlicense (public domain)**.

Install paths from `README.md`:
- `switch-alsa-ucm2/tegra-snd-t210r.conf` →
  `/usr/share/alsa/ucm2/tegra-snd-t210r/tegra-snd-t210r.conf` (`Syntax 2`,
  `File "/tegra-snd-t210r/HiFi.conf"`), plus `switch-alsa-ucm2/HiFi.conf`
  and `VERSION` (`1.3`)
- `switch-alsa-ucm/tegra-snd-t210ref-mobile-rt565x.conf` + `HiFi` →
  `/usr/share/alsa/ucm/tegra-snd-t210ref-mobile-rt565x/` (UCM1, `VERSION`
  `1.1`, `cdev "hw:tegrasndt210ref"`)

The verb sets `ADMAIF1 Mux=I2S1`, `I2S1 Mux=ADMAIF1`,
`I2S1 Sample Rate=48000` (and `0` on disable), and disables
`x OUT MIXL/R DAC L1 Switch` and `x SPK MIXL/R DAC L1 Switch`.

| Device (UCM2 `bead533`) | Key settings |
| --- | --- |
| `Headphones` | `JackControl "x Headphone Jack"`, `PlaybackRate "48000"`, `PlaybackChannels "2"`, `x DAC1 HP Playback Volume 170,170`, `x HP Playback Volume 31,31`, `x HP Channel Switch on,on`, `x HPO MIX HPVOL Switch on`, `x HP L/R Playback Switch on`, `x OUT MIXL/R DAC L1 Switch on`, `x Stereo DAC MIXL/R DAC L1 Switch on`; `ConflictingDevice ["Speaker"]` |
| `Speaker` | `x DAC1 Speaker Playback Volume 148,148`, `x Speaker Playback Volume 35,35`, `x Speaker Channel Switch on,on`, `x SPK MIXL/R DAC L1 Switch on`, `x SPOL MIX SPKVOL L Switch on`, `x SPOR MIX SPKVOL R Switch on`, `x Stereo DAC MIXL/R DAC L1 Switch on`, `x Speaker L/R Playback Switch on`; `PlaybackVolume "x DAC1 Speaker Playback Volume"`, `PlaybackSwitch "x Speaker Channel Switch"`; `ConflictingDevice ["Headphones"]` |
| `HeadsetMic` | `JackControl "x Mic Jack"`, `CaptureRate "48000"`, `CapturePriority "100"`, `x IN1 Boost 5`, `x Stereo ADC MIXL ADC1 Switch on`, `x ADC IF1 Data Switch 2`, `x ADC MIC Capture Volume 47,0`, `x ADC Capture Switch on,off`, `x RECMIXL BST1 Switch on`; `ConflictingDevice ["DummyMic"]` |
| `DummyMic` | Capture-only dummy (`CapturePCM "hw:${CardId}"`, `CaptureRate "48000"`, `CapturePriority "100"`) to keep a source present when no headset is plugged |

UCM1 (`switch-alsa-ucm/HiFi`) has the same devices/values with explicit
`cdev "hw:tegrasndt210ref"` and `PlaybackPCM "hw:tegrasndt210ref"`.

**Historical `asound.state`:** commit `835c4b0` (2022-03-20) deleted
`switch-alsa-ucm2/asound.state` and `switch-alsa-ucm/asound.state` (11,603
lines each). Its parent's defaults were `I2S1 Sample Rate 48000`,
`ADMAIF1 Mux = I2S1`, `I2S1 Mux = ADMAIF1`, `x Speaker Channel Switch = true,true`,
`x Speaker Playback Volume = 30,30`, `x HP Channel Switch = false,false`,
`x HP Playback Volume = 0,0`, `x DAC1 Playback Volume = 175,175`,
`x IN1 Boost = 0`, `x Headphone Jack = false`. Packaging in
`https://gitlab.com/switchroot/gnu-linux/packages` @
`9f665f6f6efbe1de316c7404069e8e601fe3073f` (**Apache-2.0**;
`apkbuild/device-nintendo-nx/APKBUILD` declares `license="MIT"`) still installs
`asound.state` to `/var/lib/alsa/` and runs `alsactl restore --file
/var/lib/alsa/asound.state` + `sed` 44100→48000 Hz in
`/etc/pulse/daemon.conf`.

### 3.2 Dock/card switching (PulseAudio-era)

`switch-dock-handler/92-dp-switch.rules` (udev) on `SUBSYSTEM=="switch"`,
`KERNEL=="dp"`: on `ATTRS{state}=="1"` symlinks
`/etc/asound.conf` → `/etc/asound.conf.tegrahda` and runs `dock-hotplug`;
on `state=="0"` symlinks to `/etc/asound.conf.tegrasndt210ref`.
`switch-dock-handler/dock-hotplug` uses `pactl --server "$DH_PULSE_SERVER"
set-card-profile`: docked → `set-card-profile 1 off` (internal
`tegrasndt210ref`) and `set-card-profile 0 output:hdmi-stereo` (`tegrahda`);
undocked → `set-card-profile 1 HiFi`, `set-card-profile 0 off` (comment:
`TODO: Don't change audio card profile if headphones, but also keep order`).

### 3.3 L4T Switch kernel codec/machine driver

- DT: `https://gitlab.com/switchroot/kernel/l4t-platform-t210-switch` tag
  `linux-5.0.0`, `kernel-dts/nx-platforms/tegra210-odin-common.dtsi`
  (**GPL-2.0**, © Billy Laws / CTCaer): `rt5639: rt5639@1c` with
  `compatible = "realtek,rt5639"`, IRQ `TEGRA_GPIO(BB, 4)` rising,
  `realtek,ldo1-en-gpios = <&gpio TEGRA_GPIO(Z, 4) GPIO_ACTIVE_HIGH>`,
  `realtek,jack-detect-gpios = <&gpio TEGRA_GPIO(V, 6) GPIO_ACTIVE_LOW>`,
  `realtek,over-current-threshold-microamp = <600>`,
  `realtek,over-current-scale-factor = <2>`,
  `realtek,external-microphone`, `realtek,sel-jd-source = <4>`,
  `realtek,jack-detect-is-jd1`, `realtek,eq-config-type = <0>`, and
  `tegra_sound` with `nvidia,model = "tegra-snd-t210ref-mobile-rt565x"`,
  DAI link `rt565x-playback` (`codec-dai-name = "rt5640-aif1"`) + SPDIF DIT.
- Codec: `https://gitlab.com/switchroot/kernel/l4t-kernel-4.9` branch
  `linux-5.0.0-dev`, `sound/soc/codecs/rt5640.c` (GPL v2, © Realtek /
  NVIDIA / CTCaer 2021–2022): per-model speaker EQ tables
  (`eq_speakers_list_odin[]`, `_vali[]`, `_frig[]` via
  `realtek,eq-config-type`), custom class-D init (`PR_BASE + 0x20 = 0x6110`,
  `+ 0x23 = 0x1804`), custom volume maxima
  (`CUSTOM_DAC_HP_MAX_VAL 170`, `CUSTOM_DAC_SPK_MAX_VAL 148`,
  `CUSTOM_ADC_MIC_MAX_VAL 47` — exactly the UCM values), and
  `rt5640_enable_jack_detect()` / `rt5640_jack_work()` distinguishing TRS
  headphones from TRRS headset via `rt5640_micbias1_ovcd()`, reporting
  `SND_JACK_HEADPHONE`, `SND_JACK_HEADSET` and `SND_JACK_BTN_0` (button as
  play/pause). This produces `x Headphone Jack` and `x Mic Jack`.
- Switchroot wiki changelog (`https://wiki.switchroot.org/wiki/linux/linux-changelog.md`,
  L4T Ubuntu 5.0.0): Switch 2019/Lite/OLED speaker EQ, fine DAC
  speaker/headphone volume controls, minijack mic + headset-vs-headphones
  detection, headset button; later fixes for Frig (OLED) screeching and
  muffled audio (Fedora 42 5.1.2), and "wireplumber: set audio format and
  rates for all cards" (L4S).

### 3.4 L4S PipeWire / WirePlumber rules

Repo: `https://gitlab.com/l4t-community/gnu-linux/l4s-pipeline` @
`7b02595c2a4613818ff620701bfaf2b9aad255d9`, **license Apache-2.0**.
`switch-l4t-configs/audio/switch-wireplumber/usr/share/wireplumber/wireplumber.conf.d/90-alsa-config.conf`:

```ini
monitor.alsa.rules = [
  {
    matches = [ { node.name = "alsa_output.platform-sound.HiFi__Speaker__sink" } ]
    actions = { update-props = {
        node.description     = "HiFi speaker"
        api.alsa.period-size = 1024
        api.alsa.periods     = 2
        audio.format         = "S16LE"
        audio.rate           = 48000
        audio.allowed-rates  = [ 48000 ]
        audio.channels       = 2
    } }
  }
  {
    matches = [ { api.alsa.card.name = "tegra-hda", media.class = "Audio/Sink" } ]
    actions = { update-props = { priority.session = 1005 } }
  }
]
```

Commit `b738a6b63de56ef08eb2e97cb35952c98242075d`
(2026-10-31, "configs: audio: let WirePlumber pick the output and prefer HDMI
when docked"): dropped global ACP `api.alsa.use-acp=true` /
`api.acp.auto-profile=false` / `api.acp.auto-port=false`, deleted
`99-tegra-headset.conf`, removed `node.always-process = true` (caused ~47 idle
wakeups/s and held `hw:1,0` open → `EBUSY` for plain ALSA), and set
`tegra-hda` sink `priority.session = 1005` (dock PCM 3 was 696 vs speaker
1000, Bluetooth 1010). L4S also carries a fork of Switchroot's UCM2 with
`PlaybackFormat`/`CaptureFormat` `S16_LE`, priorities
**Headphones 200 / Speaker 100 / HeadsetMic 200**, extra `DisableSequence`
muting HP/Speaker, and commented-out BT-PCM `ADMAIF2 ↔ I2S2 @ 8000 Hz`.

### 3.5 Licenses and SHA256 (Switchroot / L4S / upstream)

Licenses: `switch-l4t-configs` **Unlicense** (`http://unlicense.org/`);
`switchroot/gnu-linux/packages` **Apache-2.0** (APKBUILD declares MIT);
`l4t-platform-t210-switch` **GPL-2.0**;
`l4t-kernel-4.9` **GPL v2**; `l4s-pipeline` **Apache-2.0**; Linux-NX DT
**GPL-2.0**, `tegra_audio_graph_card.c` **GPL-2.0-only**, `rt5640.c` and
`tegra.c` **GPL v2**; `alsa-ucm-conf` **BSD-3-Clause**.

| File (ref) | SHA256 |
| --- | --- |
| `switch-l4t-configs` @ `bead533`: `switch-alsa-ucm2/tegra-snd-t210r.conf` | `aa7ba2d941b0bc385ceeeca17a44a41fd7de3d191ede7cfbf587fb9a4c3f8b20` |
| same: `switch-alsa-ucm2/HiFi.conf` | `c3d5ab65a6bcf74603200777c4705b0912d50c83668457f88950a529dd0d66a8` |
| same: `switch-alsa-ucm2/VERSION` (`1.3`) | `b6403da9b22abe355ad17208a336e658322c5d1d7ff646ca7b9229237ba4aef4` |
| same: `switch-alsa-ucm/tegra-snd-t210ref-mobile-rt565x.conf` | `8e7cbb6b4560afc39f4dad579436b88c9847308ad80ddce8bf7f1d6031b0dd3b` |
| same: `switch-alsa-ucm/HiFi` | `e81a0f904e6fcd128b186ca2862aa895bb70159eeaa6f8b9b4c60a5753be86d2` |
| same: `switch-alsa-ucm/VERSION` (`1.1`) | `1523e9e982ff804c6d979e1bb2c6f3d7bae35307e8ce458bffc0d12a442b98da` |
| same: `switch-dock-handler/92-dp-switch.rules` | `8863dc439850b8cdbae4ab9897590aed8f5f16c5a316955521af4e3bcfe865c9` |
| same: `switch-dock-handler/dock-hotplug` | `a83238970f20b2c1ffd67f3e47ca5f79620b7c2f38993daa89bac32d7b755563` |
| same: `README.md` | `77f803725ffb06049f1b92e6db81f27bd045521d543cddbae10f9c29ff9398c4` |
| same: `LICENSE` | `7e12e5df4bae12cb21581ba157ced20e1986a0508dd10d0e8a4ab9a4cf94e85c` |
| `835c4b0^`: `switch-alsa-ucm2/asound.state` (deleted 2022-03-20) | `320fea3f56e521c3487dc82909196fffc60a20171d85529b62060602d27d18ad` |
| `switchroot/gnu-linux/packages` @ `9f665f6f`: `pkgbuilds/switch-configs/PKGBUILD` | `5bc2c15d44c6d0312a823ffee20e87ad5808f9e7456f258faf403bb19588e9af` |
| same: `apkbuild/device-nintendo-nx/switch-configs.post-install` | `9099f4d27a32d940c409823df9f2c4c6b2c242eebc85d8fa5daccefa6ee15f4e` |
| `l4t-platform-t210-switch` tag `linux-5.0.0`: `kernel-dts/nx-platforms/tegra210-odin-common.dtsi` | `7300f9ca3e06f22513584059e363f5a0b824404cd766e7c8747f9b21b9f1f9c0` |
| `l4t-kernel-4.9` branch `linux-5.0.0-dev`: `sound/soc/codecs/rt5640.c` | `928e21e6815ef4292f7dc52bf213ffec1eb4b225f757123702ed33aaab07184d` |
| same: `sound/soc/tegra/tegra_rt5640.c` | `a3dbfcc8093dacd5a2e86b93833c3bd61a10a4006c84fcc248f8c498bd78ce03` |
| `l4s-pipeline` @ `7b02595`: `.../wireplumber.conf.d/90-alsa-config.conf` | `9724a71f77e74b4ce1ad09aaa76ead9ff2e22255e5dfb15480bedb0409d33bf8` |
| same: `.../conf.d/tegra-snd-t210r/HiFi.conf` | `bd1e26c15dc32e5a686ba649d6e52130865e0be021e5ff436e48507887e9daaa` |
| same: `.../conf.d/tegra-snd-t210r/tegra-snd-t210r.conf` | `e5594413736147f474fd54762f7bb95b32eb152734d3694fccbddda4684d6406` |
| `b738a6b^`: `.../wireplumber.conf.d/99-tegra-headset.conf` (deleted) | `7229731f2ec4485b153b71df4541ab9d5649fd8863ce8d2e079c6dea12325f11` |
| `linux-nx` @ `07e0c419b`: `arch/arm64/boot/dts/nvidia/tegra210-nx.dtsi` | `49c142200404f81ef21a330d81ef729b2ea75af44a6959030cdbb1c143d17659` |
| same: `arch/arm64/boot/dts/nvidia/tegra210-odin.dts` | `85713a090cb2493b486966e30e893406266d6b905ed46e53e416dc0374d9377e` |
| same: `arch/arm64/configs/nintendo_switch_defconfig` | `a97392ede61d633910104c6778e1166391c4715345d806cd6fef245e51719511` |
| same: `sound/soc/tegra/tegra_audio_graph_card.c` | `b5b61475c9be640f3b01c41c49ee416c7ac5c29e364f96c62eb0edef54ca8b76` |
| same: `sound/soc/generic/simple-card-utils.c` | `bf3b4e8ddb5191eb1513f5a94ba401b4266663df8ecd317267da1074ba7d4263` |
| same: `sound/soc/codecs/rt5640.c` | `8fa4400bf6a96bb76f101fad1cdfd4af979817aa68689d0ec2472a703c43990e` |
| same: `sound/hda/controllers/tegra.c` | `85fa0f107c165eb0a10c12f849f948c70952541c883fa24fc66d5e10dea474ff` |
| `torvalds/linux` v6.18 (`7d0a66e4bb9081d75c82ec4957c50034cb0ea449`): `sound/soc/codecs/rt5640.c` | `e36add97c28a58770d16b78e6259b9a56719e0e298a28fa3a9675173f614f24b` |
| same: `sound/soc/tegra/tegra_audio_graph_card.c` | `bb6080cf11dbbb3d6cdda39912bf8990d4e3bf478dc4024bffe5bc6d4711e821` |
| same: `sound/hda/controllers/tegra.c` | `72ba138901ca902600194173b0254db446b37118dd25325b6d7975ef022d0256` |
| same: `sound/soc/codecs/max98357a.c` | `75b251c2eaa9aa03ae18bea9a1d134308ab8e882bde3f08523ca9f1d55797d54` |
| `alsa-ucm-conf` master: `ucm2/ucm.conf` | `3061aa94a092c143a5fbfbc81315ceb98538df9d82e51855f1d74e39f6414c3a` |

## 4. Upstream driver limitations and applicability to SwitchyOS

- Upstream `rt5640.c` supports `realtek,rt5639`, `rt5640-aif1`, DAPM routes and
  generic jack detection (`rt5640_set_jack()`), but **has no Switch EQ presets,
  no class-D amp tuning (`PR_BASE + 0x20 = 0x6110`), no 170/148 custom DAC
  limits and no TRS/TRRS over-current headset distinction** — those are
  Switchroot additions to L4T's `rt5640.c`.
- Armada's mainline `tegra_audio_graph_card.c` produces card `tegra-ape` and
  needs `hp-det`/`mic-det` GPIOs to create jack devices; Armada's DT provides
  neither. Dock audio (`tegra-hda`) has generic HDMI/DP jack polling, but
  Armada states docked TV output is not set up.
- **For our ALARM + XFCE + PipeWire system**, Armada's UCM2 files under
  `usr/share/alsa/ucm2/Tegra/rt5640/` plus `conf.d/tegra-ape/` symlinks are
  the reference that matches `tegra-ape` / `"Nintendo Switch"` and the `x `
  control prefix. PipeWire/WirePlumber ACP will expose `Speaker` and
  `Headphones` as separate ports (manual selection), and `tegra-hda` as the
  dock sink. L4S's `90-alsa-config.conf` (`S16LE`, 48000 Hz, 2 ch, period
  1024/2, `tegra-hda` `priority.session = 1005`) is reusable in principle,
  but its exact node name `alsa_output.platform-sound.HiFi__Speaker__sink` is
  **UNVERIFIED** on our kernel/DT; check with `wpctl status` /
  `pw-cli ls Node` before applying.
- **Do not copy Switchroot's UCM2 verbatim onto a mainline/Armada kernel**:
  it references `x DAC1 HP Playback Volume`, `x DAC1 Speaker Playback Volume`,
  `x ADC MIC Capture Volume`, `x Headphone Jack`, `x Mic Jack`,
  `I2S1 Sample Rate` and `JackControl`, which come from Switchroot's modified
  L4T codec/machine driver. With Armada's upstream `rt5640.c`, check the real
  control names via `amixer -c <card> scontrols` first.
- Mainline headset microphone and automatic jack switching on V1 require new
  downstream codec/machine-driver work (or porting Switchroot's L4T changes);
  **no such mainline solution was found in Armada**.

### 4.1 SwitchyOS implementation and volume safety audit

Implemented by `scripts/fetch-audio-ucm.sh` (pinned Armada
`switch-2026.12.08`, SHA-256 check on every downloaded blob),
`scripts/install-audio-ucm.sh <rootfs>` (re-verifies hashes, backs up any
existing destination with `.bak.<timestamp>` before replacement), and
`scripts/build-rootfs.sh` (adds `pipewire`, `pipewire-pulse`, `pipewire-alsa`,
`wireplumber`, `alsa-utils`, `pavucontrol`, `xfce4-pulseaudio-plugin` and calls
both UCM scripts for fresh builds).

Installed files under `/usr/share/alsa/ucm2/`:

| Destination | Source / SHA-256 |
| --- | --- |
| `Tegra/rt5640/Nintendo-Switch.conf` | Armada blob `d97640ddcf998e2a380c81bd31d5d991708493941cb096ad532f3ead3da25652` |
| `Tegra/rt5640/Nintendo-Switch-HiFi.conf` | Armada blob `4e8554cac26c08065081756552a69144b01a7d41ea3de208d50437eb4dee21f8` + safe-volume cap → `053e219a3d2f627a7df1fb81be3a2c861cb8760cccef8d61e447f5fdf407ec09` |
| `conf.d/tegra-ape/Nintendo Switch.conf` | symlink blob `708c01509d3d1c913e24bde7ccfbd4c5fc49f7f447adf79e83832d2dae03efed` → `../../Tegra/rt5640/Nintendo-Switch.conf` |
| `conf.d/tegra-ape/Nintendo Switch APE.conf` | same symlink blob |

**Volume safety audit.** In Linux-NX `sound/soc/codecs/rt5640.c`, both
`Speaker Playback Volume` and `HP Playback Volume` use
`SOC_DOUBLE_TLV(..., 39, 1, out_vol_tlv)` with
`DECLARE_TLV_DB_SCALE(out_vol_tlv, -4650, 150, 0)`:
dB = `-46.50 + 1.50 * raw`, raw range `0..39` (`-46.50 .. +12.00 dB`),
`0 dB` at raw `31`. Every numeric volume value set by the UCM sequences:

| Sequence / control | Upstream raw | Upstream dB | Installed raw | Installed dB | ≤ 0 dB? |
| --- | --- | --- | --- | --- | --- |
| `EnableSequence`: `x Speaker Playback Volume` | 35 | +6.00 dB | **30** | **-1.50 dB** | yes (capped) |
| `EnableSequence`: `x HP Playback Volume` | 29 | -3.00 dB | 29 | -3.00 dB | yes |

No other `cset` in the UCM files sets a numeric volume (all others are mux
selections or `on`/`off` switches). `PlaybackVolume` in `SectionDevice` only
names the ALSA mixer control for userspace volume; it does not set a value.
The 1.50 dB reduction on the speaker (`35 → 30`) keeps 0 dB at raw 31
reachable by the user while preventing an +6.00 dB startup burst.

## 5. UNVERIFIED / not found

- Exact contents of `/etc/asound.conf.tegrasndt210ref` and
  `/etc/asound.conf.tegrahda` as shipped in Switchroot L4T images (only
  NVIDIA's original L4T files were found externally).
- Switchroot's downstream `tegrasndt210ref.c` machine driver source in their
  L4T 4.9 kernel branches (GitLab returned HTTP 429); `tegra_rt5640.c` in
  `linux-5.0.0-dev` is NVIDIA's older `nvidia,tegra-audio-rt5640` driver.
- License of `https://github.com/theofficialgman/l4t-image-buildscripts`
  (no `LICENSE` file).
- Runtime verification of Armada's UCM2 on **V1 hardware** (Armada lists V1
  audio routing as untested) and whether L4S WirePlumber node names match an
  ALARM/XFCE system.
- Full text of Switchroot's "wireplumber: set audio format and rates for all
  cards" changelog entry; the concrete rules were found in `l4s-pipeline`.

## 6. Source index

- Armada tag: `https://github.com/ETCHDEV/armada/releases/tag/switch-2026.12.08`
  (tree `.../tree/switch-2026.12.08`, branch `.../tree/nintendo-switch`);
  UCM2 under `devices/nintendo-switch/system_files/usr/share/alsa/ucm2/{Tegra/rt5640,conf.d/tegra-ape}/`;
  docs `HOW-IT-WORKS.md`, `KNOWN-ISSUES.md`, `LICENSE.md`,
  `kernel/build-kernel.sh`, `kernel/PATCHES.md`.
- Switchroot configs: `https://gitlab.com/switchroot/switch-l4t-configs/-/tree/bead5330ef2ae2e37d9f321bf6063cee8f2082f5`
  and commit `835c4b00cc0400aa1840bcdce6c4d4ebe99dbff6`.
- Switchroot packages: `https://gitlab.com/switchroot/gnu-linux/packages/-/tree/9f665f6f6efbe1de316c7404069e8e601fe3073f`.
- Switchroot kernels: `https://gitlab.com/switchroot/kernel/l4t-platform-t210-switch/-/tree/linux-5.0.0`,
  `https://gitlab.com/switchroot/kernel/l4t-kernel-4.9/-/tree/linux-5.0.0-dev`.
- L4S PipeWire/UCM2: `https://gitlab.com/l4t-community/gnu-linux/l4s-pipeline/-/tree/7b02595c2a4613818ff620701bfaf2b9aad255d9`,
  commit `b738a6b63de56ef08eb2e97cb35952c98242075d`.
- Armada kernel: `https://gitlab.com/l4t-community/kernel/linux-nx/-/tree/07e0c419b9f53fd74c82cf918dab939e45484f73`.
- Upstream Linux v6.18: `https://github.com/torvalds/linux/tree/7d0a66e4bb9081d75c82ec4957c50034cb0ea449`.
- ALSA UCM2 lookup: `https://github.com/alsa-project/alsa-ucm-conf/blob/master/ucm2/ucm.conf`;
  Tegra HDA UCM: `ucm2/Tegra/tegra-hda/{tegra-hda.conf,tegra-hda-HiFi.conf}`.
- Switchroot wiki changelog: `https://wiki.switchroot.org/wiki/linux/linux-changelog.md`.
