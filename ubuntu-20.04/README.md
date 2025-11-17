Yep, totally—let’s turn this into a **README that doubles as a blueprint for an interactive setup script**.

Below is a version you can:

* Paste into a `README.md`
* Walk through manually with Claude
* Later turn into a script (Python/Bash) that:

  * prints instructions
  * prints commands for you to copy/paste
  * then asks: **“Did this work?” (y/n)**
  * branches / logs based on your answers

I’ll structure each step with:

* **Step ID**
* **Goal**
* **Actions / Commands**
* **Expected Result**
* **Script Prompt Suggestion** (what the script should ask you)

---

# GPU Passthrough VM Setup – Interactive Checklist

**Target machine:**
Legion Pro 5 – Ubuntu 24.04 host, Intel iGPU + NVIDIA RTX 4070.

**Goal:**

* Host uses **Intel iGPU** for display.
* Guest VM (Ubuntu 20.04) runs in a **window** (SPICE/QXL) you can fullscreen.
* VM has full access to **RTX 4070** for CUDA / GPU workloads.
* Nice integration: clipboard, file sharing, USB, audio.

Later, this README can be turned into an **interactive helper script** that:

1. Prints each step (what & why).
2. Shows the command to run.
3. Asks you: **“Did it work? (y/n)”**
4. Saves notes or guides troubleshooting.

---

## S0 – Baseline: We're on the Right Machine

**Goal:** Confirm we're on the Legion laptop and on Ubuntu 24.04.

**Actions / Commands:**

```bash
hostnamectl
lsb_release -a || cat /etc/os-release
```

**Expected Result:**

* `hostnamectl` shows your Legion machine (e.g. `Legion-Pro-5-2404`).
* OS is Ubuntu 24.04 (Noble).

**Script Prompt Suggestion:**

> S0: Are you on the correct machine (Legion laptop with Ubuntu 24.04)? (y/n)

If **n** → script should tell you to switch machines and stop.

**STATUS: ✅ PASSED**

**Notes:**
- Hostname: `rysch01-Legion-Pro-5-2404`
- OS: Ubuntu 24.04.3 LTS (Noble)
- Hardware: Lenovo Legion Pro 5 16IRX8
- Kernel: Linux 6.14.0-35-generic
- Date completed: 2025-11-14

---

## S1 – Verify Both GPUs Are Visible

**Goal:** Confirm Intel iGPU + NVIDIA dGPU are both present.

**Command:**

```bash
lspci | grep -E "VGA|3D"
```

**Expected Result (example):**

You should see **two lines**, something like:

* `00:02.0 VGA compatible controller: Intel Corporation Raptor Lake-S UHD Graphics (rev 04)`
* `01:00.0 VGA compatible controller: NVIDIA Corporation AD106M [GeForce RTX 4070 Max-Q / Mobile] (rev a1)`

**If you only see NVIDIA:** BIOS is still in **Discrete** mode. You must set graphics mode to **Dynamic/Hybrid** and retry.

**Script Prompt Suggestion:**

> S1: Did you see *both* Intel (00:02.0) and NVIDIA (01:00.0) GPUs listed? (y/n)

If **n** → script prints:
"Switch BIOS graphics to Dynamic/Hybrid (not Discrete), reboot, then rerun S1."

**STATUS: ✅ PASSED**

**Notes:**
- Intel iGPU: `00:02.0 VGA compatible controller: Intel Corporation Raptor Lake-S UHD Graphics (rev 04)`
- NVIDIA dGPU: `01:00.0 VGA compatible controller: NVIDIA Corporation AD106M [GeForce RTX 4070 Max-Q / Mobile] (rev a1)`
- BIOS is correctly set to Dynamic/Hybrid mode
- Date completed: 2025-11-14

---

## S2 – Check IOMMU Groups

**Goal:** Confirm that the NVIDIA GPU is isolated with its audio device only.

**Command:**

```bash
for d in /sys/kernel/iommu_groups/*/devices/*; do
    n=${d#*/iommu_groups/*}; n=${n%%/*}; echo "Group $n: $(basename "$d")";
done
```

**Expected Result (key bits):**

Look for:

* `Group 0: 0000:00:02.0`  ← Intel iGPU
* `Group 15: 0000:01:00.0` ← NVIDIA GPU
* `Group 15: 0000:01:00.1` ← NVIDIA HDMI audio
* NVMe, Ethernet, USB are in **different** groups.

If Group 15 contains only `01:00.0` and `01:00.1`, you're golden.

**Script Prompt Suggestion:**

> S2: Is the NVIDIA GPU (01:00.0) in a group only with 01:00.1 (audio), and nothing else? (y/n)

If **n** → script should warn about messy IOMMU groups and suggest *stopping or switching to a different machine*.
On your Legion, this should be **y**.

**STATUS: ✅ PASSED**

**Notes:**
- Group 0: `0000:00:02.0` (Intel iGPU) - isolated
- Group 15: `0000:01:00.0` (NVIDIA GPU) + `0000:01:00.1` (NVIDIA Audio) - perfectly isolated!
- IOMMU groups are clean and ideal for GPU passthrough
- Other devices (NVMe, Ethernet, USB) are in separate groups as expected
- Date completed: 2025-11-14

---

## S3 – Enable IOMMU in GRUB

**Goal:** Turn on Intel VT-d / IOMMU in the kernel.

**Commands:**

Edit GRUB:

```bash
sudo nano /etc/default/grub
```

Find:

```text
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash"
```

Change to:

```text
GRUB_CMDLINE_LINUX_DEFAULT="quiet splash intel_iommu=on iommu=pt"
```

Save, then:

```bash
sudo update-grub
sudo reboot
```

**Verification after reboot:**

```bash
dmesg | grep -e DMAR -e IOMMU
```

You want to see lines indicating IOMMU/DMAR is active, e.g.:

* `DMAR: IOMMU enabled`
* `DMAR: Intel-IOMMU enabled`

**Script Prompt Suggestion:**

> S3: Did you see DMAR/IOMMU enabled messages in dmesg? (y/n)

If **n** → script suggests double-checking the GRUB line and rerunning `update-grub`.

**STATUS: ✅ PASSED**

**Notes:**
- GRUB updated with: `GRUB_CMDLINE_LINUX_DEFAULT="quiet splash intel_iommu=on iommu=pt"`
- IOMMU successfully enabled after reboot
- Verification output shows:
  - `DMAR: IOMMU enabled`
  - `DMAR-IR: Enabled IRQ remapping in x2apic mode`
  - `DMAR: Intel(R) Virtualization Technology for Directed I/O`
- Date completed: 2025-11-15

---

## S4 – Install Virtualization Stack

**Goal:** Ensure KVM, QEMU, libvirt, virt-manager, and OVMF are installed and libvirtd is running.

**Commands:**

```bash
sudo apt update
sudo apt install qemu-kvm libvirt-daemon-system libvirt-clients virt-manager ovmf
sudo systemctl enable --now libvirtd
sudo usermod -aG libvirt,kvm $USER
```

> You'll need to log out and back in (or reboot) after changing group membership.

**Verification:**

After re-login:

```bash
virsh list --all
```

Should run without error (list might be empty).

**Script Prompt Suggestion:**

> S4: Did `virsh list --all` run without errors? (y/n)

If **n** → script prints common hints: "Is libvirtd running? Are you in the libvirt group? Try rebooting and retrying S4."

**STATUS: ✅ PASSED**

**Notes:**
- All required packages already installed:
  - qemu-system-x86: v1:8.2.2+ds-0ubuntu1.10
  - libvirt-daemon-system: v10.0.0-2ubuntu8.9
  - virt-manager: v1:4.1.0-3ubuntu0.1
  - ovmf: v2024.02-2ubuntu0.4
- User is in `libvirt` group
- libvirtd service is active and running
- `virsh list --all` runs successfully (empty list - no VMs yet)
- Date completed: 2025-11-14

---

## S5 – Record NVIDIA GPU & Audio Device IDs

**Goal:** Grab PCI vendor:device IDs for the GPU and its audio function.

**Command:**

```bash
lspci -nn | grep -E "01:00.0|01:00.1"
```

**Expected Result (example):**

```text
01:00.0 VGA compatible controller: NVIDIA Corporation AD106M [GeForce RTX 4070 Max-Q / Mobile] [10de:2860]
01:00.1 Audio device: NVIDIA Corporation Device [10de:22bd]
```

We care about the `[10de:2860]` and `[10de:22bd]` bits (your IDs may differ slightly).

**Script Prompt Suggestion:**

> S5: Note down your GPU IDs (e.g. 10de:2860, 10de:22bd). Have you copied them somewhere safe? (y/n)

Script could also log them into a file, e.g. `gpu_ids.txt`.

**STATUS: ✅ PASSED**

**Notes:**
- GPU ID: `10de:2860` (NVIDIA Corporation AD106M [GeForce RTX 4070 Max-Q / Mobile])
- Audio ID: `10de:22bd` (NVIDIA Corporation Device)
- **IMPORTANT: These IDs will be used in S6 for vfio-pci binding**
- Date completed: 2025-11-14

---

## S6 – Bind NVIDIA GPU to `vfio-pci` and Blacklist `nvidia` on Host

**Goal:** Make the host leave the 4070 alone so only the VM can use it.

> After this step, **host will not use the 4070 at all**. That’s okay; host uses Intel iGPU.

**Commands:**

1. Create VFIO config:

```bash
sudo nano /etc/modprobe.d/vfio.conf
```

Paste (substitute your actual IDs):

```text
options vfio-pci ids=10de:2860,10de:22bd
```

2. Blacklist NVIDIA drivers on host:

```bash
sudo nano /etc/modprobe.d/blacklist-nvidia.conf
```

Paste:

```text
blacklist nvidia
blacklist nvidia_drm
blacklist nvidia_uvm
```

3. Rebuild initramfs and reboot:

```bash
sudo update-initramfs -u
sudo reboot
```

**Verification:**

```bash
lspci -k | grep -A3 "01:00.0"
```

Expect:

```text
Kernel driver in use: vfio-pci
```

(and **not** `nvidia`).

**Script Prompt Suggestion:**

> S6: After reboot, does `lspci -k` show `vfio-pci` as the driver for 01:00.0? (y/n)

If **n** → script suggests double-checking `vfio.conf` IDs and `blacklist-nvidia.conf`, then re-running `update-initramfs -u` and reboot.

**STATUS: ✅ PASSED**

**Notes:**
- Created `/etc/modprobe.d/vfio.conf` with: `options vfio-pci ids=10de:2860,10de:22bd`
- Created `/etc/modprobe.d/blacklist-nvidia.conf` to blacklist nvidia drivers
- Created `/etc/modules-load.d/vfio.conf` to load vfio modules early
- Added vfio modules to `/etc/initramfs-tools/modules`
- Rebuilt initramfs and rebooted
- GPU successfully bound to vfio-pci: `Kernel driver in use: vfio-pci`
- Host now uses Intel iGPU only, RTX 4070 is reserved for VM passthrough
- Date completed: 2025-11-15

---

## S7 – Create Ubuntu 20.04 VM (Basic)

**Goal:** Create a standard VM with UEFI, virtio devices, and QXL+SPICE display.

> **Storage Options:** You have 3 choices for VM storage. Pick ONE:
> - **Option 1 (Recommended for fresh start):** Create new disk image + use shared folders for files
> - **Option 2 (Advanced):** Pass through existing Ubuntu 20.04 partition directly (if migrating from dual-boot)
> - **Option 3:** Create new disk image only (isolated VM)

---

### S7a – Option 1: New VM with Disk Image + Shared Folders (RECOMMENDED)

**What you get:**
- Fresh Ubuntu 20.04 installation
- Separate from host filesystem
- Easy file sharing via virtiofs (configured in S12)

**Actions (GUI in virt-manager):**

1. Launch **Virtual Machine Manager**:
   ```bash
   virt-manager
   ```

2. **Create a new virtual machine** → Click "+" icon

3. **Source:** Local install media (ISO)
   - Browse to: `/home/rysch01/Downloads/ubuntu-20.04.6-desktop-amd64.iso`
   - OS should auto-detect as Ubuntu 20.04

4. **Memory:** 8192 MB (8 GB)

5. **CPUs:** 6-8 cores

6. **Disk:** Create 60-80 GB disk image

7. **Name:** `ubuntu20-gpu` (important for S15-S18 scripts)

8. **✅ CHECK** "Customize configuration before install"

9. **Customize settings:**
   - **Overview:**
     - Chipset: **Q35**
     - Firmware: **BIOS** (NOT UEFI - use default BIOS firmware)
   - **CPUs:**
     - ✅ Check **"Copy host CPU configuration"** (gives host-passthrough)
   - **Boot Options:**
     - ✅ Enable boot menu
     - VirtIO Disk 1 at top of boot order
   - **Disk:**
     - Disk bus: **VirtIO**
   - **NIC:**
     - Device model: **virtio**
   - **Video:**
     - Model: **QXL**
   - **Display:**
     - Type: **Spice server**

10. **Begin Installation** and install Ubuntu 20.04 normally
    - **Normal installation** (not minimal)
    - ✅ Download updates while installing
    - ❌ Do NOT install third-party software (we'll install NVIDIA drivers manually in S10)

> **⚠️ IMPORTANT - BIOS vs UEFI:**
> - Use **BIOS firmware** (default), NOT UEFI
> - Ubuntu 20.04 installer has issues with UEFI in VMs (crashes to UEFI shell)
> - BIOS works reliably and supports GPU passthrough perfectly
> - You can adjust RAM/CPU resources after VM creation if needed

---

### S7b – Option 2: Use Existing Ubuntu 20.04 Partition (ADVANCED)

**What you get:**
- Boot your existing Ubuntu 20.04 from `/dev/nvme0n1p5` as a VM
- No reinstallation needed
- All your files, apps, and settings already there

⚠️ **WARNING:**
- **NEVER** boot Ubuntu 20.04 from GRUB while VM is running
- Only ONE can use the partition at a time
- Consider backing up the partition first

**Actions (GUI in virt-manager):**

1. Launch **Virtual Machine Manager**

2. **Create a new virtual machine** → Manual install

3. **OS:** Linux → Ubuntu 20.04

4. **Memory:** 8192 MB

5. **CPUs:** 6-8 cores

6. **Disk:**
   - Choose **"Select or create custom storage"**
   - Click **"Manage..."**
   - Navigate to: `/dev/nvme0n1p5` (your existing Ubuntu 20.04 partition)
   - **Disk bus:** VirtIO

7. **Name:** `ubuntu20-gpu`

8. **✅ CHECK** "Customize configuration before install"

9. **Customize settings:** (same as Option 1)
   - Chipset: Q35
   - Firmware: UEFI OVMF
   - CPU: host-passthrough
   - NIC: virtio
   - Video: QXL
   - Display: Spice

10. **Begin Installation** (it will boot your existing Ubuntu 20.04)

---

### S7c – Option 3: New VM with Isolated Disk (Simple)

Same as **Option 1** but without shared folders. Completely isolated VM.

In customization:

* Machine type: **Q35** (if available).
* Firmware: OVMF.
* CPU model: set to **host-passthrough**.
* Disk bus: **virtio**.
* NIC model: **virtio**.
* Display: **Spice**.
* Video: **QXL**.

Then start installation and install Ubuntu 20.04 normally.

**Verification:**

You can boot into Ubuntu 20.04 desktop in a window.

**Script Prompt Suggestion:**

> S7: Were you able to create the VM and boot into Ubuntu 20.04 desktop successfully via virt-manager? (y/n)

If **n** → script instructs to fix VM creation issues before moving on.

**STATUS: ✅ PASSED**

**Notes:**
- VM Name: `ubuntu20.04` (virsh name - can be renamed if needed)
- Used **BIOS firmware** instead of UEFI (UEFI caused boot issues with Ubuntu 20.04 installer)
- Configuration: Q35 chipset, host-passthrough CPU, VirtIO disk/NIC, QXL video, Spice display
- Resources: 12 cores, 16 GB RAM (89192 MB), 64 GB storage
- Ubuntu 20.04.6 installed successfully with normal installation
- Download updates enabled during install, third-party graphics drivers NOT installed (will do manually in S10)
- Auto-login configured (no password required)
- VM boots successfully to Ubuntu 20.04 desktop
- Date completed: 2025-11-15

---

## S8 – Attach NVIDIA GPU + Audio to the VM

**Goal:** Add passthrough GPU & audio as PCI devices while **keeping QXL for display**.

**Actions:**

1. Shut down the VM.
2. In virt-manager: open VM → **Show virtual hardware details**.
3. Click **Add Hardware → PCI Host Device**.
4. Add:

   * `01:00.0` (GPU)
   * `01:00.1` (audio)

**Important:** Do **not** remove QXL/Spice yet. We want:

* QXL + Spice = windowed GUI
* NVIDIA GPU = compute / accelerated device inside guest

**Verification:**

VM hardware list shows:

* Video QXL
* Display Spice
* PCI Host Device 01:00.0
* PCI Host Device 01:00.1

**Script Prompt Suggestion:**

> S8: Did you successfully add 01:00.0 and 01:00.1 as PCI Host Devices in the VM? (y/n)

---

## S9 – Boot VM With GPU Attached

**Goal:** Confirm the VM still boots with GPU passthrough attached.

**Action:**

Start the VM from virt-manager.

**Expected Result:**

* VM boots to Ubuntu 20.04 login in the Spice window.
* No kernel panic, no immediate crash.

If it hangs or behaves weirdly, you and Claude can stop here and debug GPU passthrough specifics (e.g. vBIOS, extra QEMU args) before continuing.

**Script Prompt Suggestion:**

> S9: Does the VM still boot successfully with the GPU attached? (y/n)

If **n** → script prints:
"Stop here and debug passthrough issues with your helper (possible vBIOS / QEMU arg tweaks)."

**STATUS: ✅ PASSED**

**Notes:**
- PCI devices `0000:01:00.0` (GPU) and `0000:01:00.1` (Audio) successfully attached to VM
- Initial boot crashed due to insufficient RAM allocation
- Fixed by redistributing RAM resources in virt-manager
- VM now boots successfully with GPU passthrough attached
- Ubuntu 20.04 desktop loads normally in Spice window
- QXL display still active (GPU not yet active until NVIDIA drivers installed in S10)
- Date completed: 2025-11-15

---

## S10 – Install NVIDIA Drivers *Inside the VM*

**Goal:** Make the guest OS see and use the RTX 4070.

**Commands (inside the VM):**

```bash
sudo apt update
sudo ubuntu-drivers autoinstall
sudo reboot
```

**Verification (inside VM):**

```bash
nvidia-smi
```

**Expected Result:**

You see an NVIDIA driver version, the RTX 4070 name, and no errors.

**Script Prompt Suggestion:**

> S10: Does `nvidia-smi` inside the VM show the RTX 4070 without errors? (y/n)

If **n** → script suggests verifying that the GPU is attached and `ubuntu-drivers autoinstall` completed successfully.

**STATUS: ✅ PASSED**

**Notes:**
- NVIDIA drivers installed successfully inside VM using `ubuntu-drivers autoinstall`
- Driver Version: 570.133.20 with CUDA 12.8
- GPU detected: NVIDIA GeForce RTX 4070 Max-Q/Mobile
- GPU status: Idle (P8 power state, 1W/55W, 44°C temp)
- Display status shows "Off" (normal - VM uses QXL/Spice for display, GPU available for compute)
- GPU passthrough fully functional and ready for CUDA/compute workloads
- Date completed: 2025-11-15

---

## S11 – Enable Better Window Integration (Spice Agent + Guest Agent)

**Goal:** Clipboard, dynamic resizing, better UX between host and VM.

**Commands (inside VM):**

```bash
sudo apt install spice-vdagent qemu-guest-agent
sudo systemctl enable --now qemu-guest-agent
sudo reboot
```

**Expected Result:**

* Fullscreen in virt-manager works nicely.
* Resolution adapts.
* Copy/paste between host and VM works for text.

**Script Prompt Suggestion:**

> S11: After installing agents, does fullscreen + copy/paste between host and VM work? (y/n)

**STATUS: ✅ PASSED**

**Notes:**
- Installed `spice-vdagent` and `qemu-guest-agent` inside VM
- Note: `qemu-guest-agent` doesn't use systemctl enable (socket-activated or auto-starts)
- Added Spice vdagent channel device: **Channel → Spice agent (spicevmc)** with target `com.redhat.spice.0`
- Clipboard sharing (copy/paste) between host and VM now works
- Dynamic resolution and better mouse integration enabled
- Date completed: 2025-11-15

---

## S12 – Optional: Shared Folder via virtiofs

**Goal:** Simple, fast shared folder between host and VM.

**Host Setup:**

```bash
mkdir -p ~/vmshare
```

In virt-manager:

1. VM → Details → **Add Hardware → Filesystem**.
2. Type: **virtiofs**.
3. Source path: `/home/YOURUSER/vmshare`
4. Target name: `vmshare`.

**Guest Setup (inside VM):**

```bash
sudo mkdir -p /mnt/vmshare
sudo mount -t virtiofs vmshare /mnt/vmshare
```

**Expected Result:**

Files dropped in `~/vmshare` on host appear in `/mnt/vmshare` in the VM.

**Script Prompt Suggestion:**

> S12: Can you see files from `~/vmshare` on the host inside `/mnt/vmshare` on the VM? (y/n)

---

## S13 – Optional: USB Device Passthrough

**Goal:** Attach specific USB devices to VM when needed.

**Actions:**

With VM running:

* In VM window → menu → **Virtual Machine → Redirect USB device**.
* Pick a device (e.g., a USB thumb drive).

**Expected Result:**

Device appears inside VM as if plugged directly there.

**Script Prompt Suggestion:**

> S13: Were you able to redirect a USB device and see it inside the VM? (y/n)

---

## S14 – Summary & Snapshot

**Goal:** Confirm everything works and optionally snapshot the VM.

At this point you should have:

* Windowed/fullscreen 20.04 VM.
* NVIDIA GPU visible & usable in VM (`nvidia-smi` works).
* Clipboard working.
* Optional shared folder and USB passthrough.

**Script Prompt Suggestion:**

> S14: Did all core goals work (VM in window, GPU in VM, host still usable)? (y/n)

If **y** → script can print:
“✅ Setup complete. Consider creating a VM snapshot/checkpoint now.”

---

Checkpoint 1 - notify user reached this

* **Now**: you and Claude run through **S0–S14** as-is.
* **After that**: you apply **S15–S18** to switch from “GPU always belongs to VM” → “GPU can be dynamically given to host or VM at start time”.
* Spot networking and desktop PCIe can come *after* this.

(These steps assume S0–S14 are done and working.)

---

# 🔄 S15–S18 – Dynamic GPU Ownership (Host ↔ VM at Start Time)

**Goal of this section:**
Instead of the 4070 *always* belonging to VFIO/the VM, we’ll:

* Let the **host use the 4070 normally** by default
* Provide a script to **move the 4070 to VFIO and start the VM with passthrough**
* Provide another script to **return the 4070 to the host** when the VM is done

So at VM start time you pick:

* “Run VM **without** taking GPU from host”
  → just don’t run the “with-GPU” script
* “Run VM **with** 4070 passthrough”
  → run the special start script, GPU moves host → VM

> ⚠️ Important: Do these steps **only after** S0–S14 are working and your VM can use the GPU with the permanent VFIO setup.

---


## S15 – Undo Permanent VFIO Binding (Convert Back to Host-First Mode)

**Goal:**
Remove the “GPU is always VFIO-only” setting from S6 so that, after reboot, the **4070 goes back to the host (nvidia driver)** by default.

### Actions:

1. Remove (or disable) VFIO config:

```bash
sudo mv /etc/modprobe.d/vfio.conf /etc/modprobe.d/vfio.conf.disabled 2>/dev/null || echo "vfio.conf not found, OK"
```

2. Remove (or disable) NVIDIA blacklist:

```bash
sudo mv /etc/modprobe.d/blacklist-nvidia.conf /etc/modprobe.d/blacklist-nvidia.conf.disabled 2>/dev/null || echo "blacklist-nvidia.conf not found, OK"
```

3. Rebuild initramfs and reboot:

```bash
sudo update-initramfs -u
sudo reboot
```

4. After reboot, verify the 4070 is back on the **host**:

```bash
lspci -k | grep -A3 "01:00.0"
```

**Expected Result:**

You should see:

```text
Kernel driver in use: nvidia
```

(and **not** `vfio-pci`).

Your VM XML still has the GPU attached, but since you’re not starting it yet, that’s fine.

**Script Prompt Suggestion:**

> S15: After reboot, does `lspci -k` show `nvidia` as the driver for 01:00.0 (and not vfio-pci)? (y/n)

If **n** → double-check that `vfio.conf` and `blacklist-nvidia.conf` really got disabled, then rerun `update-initramfs -u` and reboot again.

---

## S16 – Make Sure You Know Your GPU BDFs ( again )

**Goal:**
Confirm the PCI addresses of the GPU and its audio function (we’ll hardcode these in the scripts).

### Action:

```bash
lspci -nn | grep -E "01:00.0|01:00.1"
```

**Expected Result (example):**

```text
01:00.0 VGA compatible controller: NVIDIA Corporation AD106M [GeForce RTX 4070 Max-Q / Mobile] [10de:2860]
01:00.1 Audio device: NVIDIA Corporation Device [10de:22bd]
```

We care about:

* BDFs: `0000:01:00.0` and `0000:01:00.1`
* IDs: `10de:2860`, `10de:22bd` (for reference)

**Script Prompt Suggestion:**

> S16: Did you confirm the GPU is at 0000:01:00.0 and its audio at 0000:01:00.1? (y/n)

If **n** → adjust the BDFs in the scripts in S17/S18 accordingly.

---

## S17 – Create “Start VM With GPU” Script

**Goal:**
Make a script that:

1. Ensures VFIO is loaded
2. Unbinds GPU + audio from `nvidia`
3. Binds them to `vfio-pci`
4. Starts your VM (the one that has GPU hostdev entries)

> I’ll assume your VM name in libvirt is `ubuntu20-gpu`.
> If it’s just `ubuntu20` or something else, adjust accordingly.

### Actions:

Create the script:

```bash
sudo nano /usr/local/bin/start-ubuntu20-with-gpu.sh
```

Paste this (edit VM name if needed):

```bash
#!/usr/bin/env bash
set -e

VM_NAME="ubuntu20-gpu"   # CHANGE THIS if your VM has a different name
GPU_BDF="0000:01:00.0"
AUDIO_BDF="0000:01:00.1"

echo "[*] Loading vfio-pci..."
sudo modprobe vfio-pci

echo "[*] Making sure no processes are using the GPU on host..."
# Optional: you can add checks for nvidia-smi here

echo "[*] Unbinding GPU and audio from current driver (likely nvidia)..."
if [ -e "/sys/bus/pci/devices/$GPU_BDF/driver/unbind" ]; then
  echo "$GPU_BDF" | sudo tee /sys/bus/pci/devices/$GPU_BDF/driver/unbind
fi

if [ -e "/sys/bus/pci/devices/$AUDIO_BDF/driver/unbind" ]; then
  echo "$AUDIO_BDF" | sudo tee /sys/bus/pci/devices/$AUDIO_BDF/driver/unbind
fi

echo "[*] Binding GPU and audio to vfio-pci..."
echo "$GPU_BDF"  | sudo tee /sys/bus/pci/drivers/vfio-pci/bind
echo "$AUDIO_BDF" | sudo tee /sys/bus/pci/drivers/vfio-pci/bind

echo "[*] Starting VM $VM_NAME ..."
virsh start "$VM_NAME"

echo "[*] Done. VM should now be running with GPU passthrough."
```

Save & exit, then make it executable:

```bash
sudo chmod +x /usr/local/bin/start-ubuntu20-with-gpu.sh
```

**How to use it:**

* When you want the **VM to steal the GPU from the host**, run:

```bash
sudo /usr/local/bin/start-ubuntu20-with-gpu.sh
```

* Your host will stop using the 4070; the VM will take over.

**Script Prompt Suggestion:**

> S17: Did `start-ubuntu20-with-gpu.sh` run without errors and start your VM? (y/n)

(You’ll test this in S18.)

---

## S18 – Create “Return GPU to Host” Script

**Goal:**
When the VM is shut down, we want an easy way to:

1. Unbind GPU + audio from vfio-pci
2. Bind them back to `nvidia`
3. Optionally reload nvidia modules if needed

> **Important:** Shut down the VM first from virt-manager or `virsh shutdown`.

### Actions:

Create the script:

```bash
sudo nano /usr/local/bin/return-gpu-to-host.sh
```

Paste:

```bash
#!/usr/bin/env bash
set -e

GPU_BDF="0000:01:00.0"
AUDIO_BDF="0000:01:00.1"

echo "[*] Making sure VM is not running (you should have shut it down already)."

echo "[*] Unbinding GPU and audio from vfio-pci..."
if [ -e "/sys/bus/pci/devices/$GPU_BDF/driver/unbind" ]; then
  echo "$GPU_BDF" | sudo tee /sys/bus/pci/devices/$GPU_BDF/driver/unbind
fi

if [ -e "/sys/bus/pci/devices/$AUDIO_BDF/driver/unbind" ]; then
  echo "$AUDIO_BDF" | sudo tee /sys/bus/pci/devices/$AUDIO_BDF/driver/unbind
fi

echo "[*] Loading nvidia drivers..."
sudo modprobe nvidia nvidia_drm nvidia_uvm || true

echo "[*] Binding GPU and audio back to nvidia (if available)..."
if [ -d "/sys/bus/pci/drivers/nvidia" ]; then
  echo "$GPU_BDF"   | sudo tee /sys/bus/pci/drivers/nvidia/bind
  echo "$AUDIO_BDF" | sudo tee /sys/bus/pci/drivers/nvidia/bind
else
  echo "[!] nvidia driver directory not found, is the driver installed?"
fi

echo "[*] Done. GPU should now be back on the host."
```

Save & exit, then:

```bash
sudo chmod +x /usr/local/bin/return-gpu-to-host.sh
```

### Test the full flow:

1. Reboot so you’re in a clean **host-owns-GPU** state.

2. Confirm GPU is using `nvidia`:

   ```bash
   lspci -k | grep -A3 "01:00.0"
   ```

3. Start the VM *without* GPU (if you have such a VM) OR:

   * Run:

     ```bash
     sudo /usr/local/bin/start-ubuntu20-with-gpu.sh
     ```

   * VM should start and use the GPU.

4. Shut down the VM.

5. Run:

   ```bash
   sudo /usr/local/bin/return-gpu-to-host.sh
   ```

6. Check again:

   ```bash
   lspci -k | grep -A3 "01:00.0"
   ```

   Expected: `Kernel driver in use: nvidia`.

**Script Prompt Suggestion:**

> S18: After running the start/return scripts, does the GPU correctly move between `nvidia` (host) and `vfio-pci` (VM)? (y/n)

If **n** → you and Claude can debug based on the console output of the scripts.

---

## How This Feels in Daily Use

Now you have these modes:

### 🟢 Host-only (GPU + host, no VM):

* Just boot normally and do nothing.
* GPU is bound to `nvidia`.
* You can use it for host CUDA, graphics, etc.

### 🟣 VM-with-GPU mode:

* Run:

  ```bash
  sudo /usr/local/bin/start-ubuntu20-with-gpu.sh
  ```

* GPU gets moved to VFIO.

* VM starts with full passthrough.

### 🔵 After VM is done:

* Shut down VM.

* Run:

  ```bash
  sudo /usr/local/bin/return-gpu-to-host.sh
  ```

* GPU is back on host.

You’ve now got exactly what you asked for:

> “When the VM opens, I can choose who gets the GPU – host or VM.”

(Choice happens by which script you run.)

---
Checkpoint 2
Perfect — here are the **next sections**, ready to append **after S15–S18** in your README.

These are:

* **R19–R22:** Boston Dynamics Spot networking (robot ethernet + serial-ethernet)
* **D1–D4:** Desktop PCIe-passthrough section (clean, minimal, no changes to laptop setup)

They follow the same style:
**Goal → Actions → Expected → Script Prompt.**

---

# 🟧 R19–R22 — Spot Robot Networking (Ethernet, Serial-Ethernet, and Wi-Fi)

*(These steps assume S0–S18 are already working.)*

Spot uses **Ethernet** and in many installations **Serial-over-Ethernet**.
Good news: with virtio-net, you get **native speed** and **no need for passthrough**.

You will bridge your host network interface → VM → Spot robot network.

---

## R19 – Create VM Network Bridge (Allows VM to Talk to Spot)

**Goal:**
Make a virtual bridge (br0) that shares your host NIC (Ethernet OR Wi-Fi) with the VM.
This gives the VM **near-native speed**, ideal for robot telemetry.

**Actions:**

1. Install bridge tools:

```bash
sudo apt install bridge-utils
```

2. Create netplan bridge file:

```bash
sudo nano /etc/netplan/90-bridge.yaml
```

Paste this template (adjust `wlp*` or `enp*` to your actual NIC name):

```yaml
network:
  version: 2
  renderer: NetworkManager
  ethernets:
    enp0s31f6: {}    # your host ethernet or wifi interface (wifi works too)
  bridges:
    br0:
      interfaces: [enp0s31f6]
      dhcp4: yes
      dhcp6: yes
```

3. Apply:

```bash
sudo netplan apply
```

4. In virt-manager:

* VM → **NIC** →
  Change from **NAT** → **Bridge**
  Choose `br0` as the bridge interface
  Device model: **virtio**

**Expected Result:**

Inside the VM:

```bash
ip a
```

Shows an IP address on the same LAN as your host.
The VM can ping Spot:

```bash
ping 192.168.X.X
```

**Script Prompt Suggestion:**

> R19: Does the VM get an IP on br0 and can you ping Spot? (y/n)

---

## R20 – Optional: Dedicated Ethernet NIC for Robot (Desktop or USB-to-Ethernet)

**Goal:**
If you want the VM to have a **separate** NIC for robot talk (e.g., prevent mixing host internet with robot LAN), you can passthrough a USB-to-Ethernet or PCIe NIC.

### Laptop method (USB NIC passthrough):

* Plug USB Ethernet adapter
* In VM window → **Virtual Machine → Redirect USB device…**
* Select the USB Ethernet adapter.

### Desktop method (PCIe NIC):

* Add as **PCI Host Device** just like the GPU.
* If in its own IOMMU group → passthrough works immediately.

**Expected Result:**
`ip a` in the VM shows an additional NIC (likely `enp7s0` or similar).

**Script Prompt Suggestion:**

> R20: Did the VM detect and use the dedicated NIC through USB/PCIe passthrough? (y/n)

---

## R21 – Serial-Over-Ethernet to Spot

Spot's E-Stop, diagnostics, and some APIs use serial-over-LAN.

**Goal:**
Ensure your VM can access the robot’s serial-over-IP ports.

**Actions:**

Inside VM:

```bash
sudo apt install socat
```

Example to forward a serial port:

```bash
socat -d -d pty,raw,echo=0 tcp:192.168.X.X:4000
```

This gives you a local `/dev/pts/##` you can use like a serial device.

**Expected Result:**
Your robot SDK or serial tools inside the VM can talk through the forwarded port.

**Script Prompt Suggestion:**

> R21: Does serial-over-LAN to Spot work through socat? (y/n)

---

## R22 – Wi-Fi Bridging (If Host Uses Wi-Fi Only)

If your host connects via Wi-Fi, `br0` still works because **NetworkManager supports wireless bridge mode** (Ubuntu 24.04+).
No extra steps beyond R19 are required.

**Goal:** VM gets full-speed Wi-Fi via bridge.

**Expected Result:**
VM gets normal internet speeds, and robot communication works.

**Script Prompt Suggestion:**

> R22: If using Wi-Fi, does the VM get full-speed internet and robot LAN access? (y/n)

---
Checkpoint 3

# 🟦 D1–D4 — Desktop PCIe Passthrough Section (For Your Second Machine)

This is a separate, clean section for when you migrate your setup to a desktop later.
The laptop setup **does not change** — you simply add these steps on the desktop.

---

## D1 – Confirm Desktop Has Multiple GPUs or iGPU

**Goal:**
Make sure the desktop has:

* Either Intel/AMD iGPU
* Or a cheap secondary PCIe GPU
* And your main GPU for passthrough

**Commands:**

```bash
lspci | grep -E "VGA|3D"
```

**Expected Result:**
You see either 2 GPUs or a GPU + iGPU.

**Script Prompt Suggestion:**

> D1: Did you confirm the desktop has at least 2 GPUs (or iGPU+GPU)? (y/n)

---

## D2 – Check IOMMU Groups on Desktop

Same command as S2:

```bash
for d in /sys/kernel/iommu_groups/*/devices/*; do 
    n=${d#*/iommu_groups/*}; n=${n%%/*}; echo "Group $n: $(basename "$d")"; 
done
```

**Expected Result:**
Your GPU and GPU-audio are isolated in one tight group (like your Legion laptop).

**Script Prompt Suggestion:**

> D2: Are the GPU and GPU-audio isolated without other devices in their group? (y/n)

If **n** → you may need ACS override (common on many desktops).

---

## D3 – Add Desktop PCIe Device Pass-Through

Any PCIe card can be passed through:

* Ethernet NIC
* NVMe controller
* PCIe AI accelerator
* FPGA
* Capture card
* USB controller
* Anything that sits cleanly in its own IOMMU group

**Actions:**
In virt-manager:

* VM → Add Hardware → **PCI Host Device**
* Select the PCIe device(s)

**Expected Result:**
Guest sees them as native hardware.

**Script Prompt Suggestion:**

> D3: Were you able to add the PCIe device(s) to the VM and see them inside the guest? (y/n)

---

## D4 – Optional: Switch Between Devices Dynamically (Like GPU Scripts)

If you want to dynamically reassign a desktop PCIe device between host and VM:

* Copy S17/S18 scripts
* Replace BDF with the PCIe device’s BDF
* Replace `nvidia` driver with the device’s driver

**Expected Result:**
Device binds/unbinds cleanly.

**Script Prompt Suggestion:**

> D4: Did your modified dynamic scripts work for PCIe devices? (y/n)

---

# ✔️ Summary of Everything After S14

You now have:

### **Dynamic GPU ownership**

Host ↔ VM switching on demand.

### **Spot networking**

* Near-native speed
* Works over Wi-Fi or Ethernet
* Can use dedicated robot NICs
* Serial-over-ethernet works inside VM

### **Desktop PCIe passthrough**

Ready for the second machine.

---

If you want, I can also:

* Add **S23–S25 for Looking Glass** (optional GPU-rendered screen sharing)
* Add **S26 for automated scripts menu** (ASCII menu where you press 1/2/3 to choose modes)
* Add **auto-detection** for GPU BDF and adaptive binding

Checkpoint 4


## Turning This Into an Interactive Script Later

When you and Claude walk through this:

* For each **S# step**, you:

  * Read the **Goal** and **Action**.
  * Run the commands.
  * Check **Expected Result**.
  * Answer the **Script Prompt** out loud (or in chat).
* Claude can then help debug any step where the answer is **n**.

Later, you (or Claude) can:

* Turn each step into:

  * A printed description (`echo "S1: ..."`),
  * The command to run (you still paste it manually, or script could offer to run some),
  * A `read -p "Did this work? (y/n) " ans` loop.
* Log answers to a file (e.g. `setup-log.txt`) so you know where things failed on another machine.

---

If you’d like, next I can:

* Draft a **skeleton Bash script** that implements the “ask if it worked (y/n)” flow for S0–S3 as a starting point that you or Claude can extend step by step.
