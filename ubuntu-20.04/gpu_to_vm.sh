#!/usr/bin/env bash
set -e

VM_NAME="ubuntu20.04"
GPU_BDF="0000:01:00.0"
AUDIO_BDF="0000:01:00.1"

echo "[*] Checking VM state..."
VM_STATE=$(virsh domstate "$VM_NAME" 2>/dev/null || echo "unknown")
if [ "$VM_STATE" != "shut off" ]; then
  echo "[!] VM '$VM_NAME' is not shut off (state: $VM_STATE). Please shut it down first."
  exit 1
fi

echo "[*] Loading vfio modules..."
sudo modprobe vfio
sudo modprobe vfio_iommu_type1
sudo modprobe vfio_pci

echo "[*] Stopping display manager to release nvidia driver..."
sudo systemctl stop gdm3 || sudo systemctl stop lightdm || sudo systemctl stop sddm || true
sleep 2

echo "[*] Unloading nvidia kernel modules..."
# Unload in reverse dependency order
sudo rmmod nvidia_uvm 2>/dev/null || true
sudo rmmod nvidia_drm 2>/dev/null || true
sudo rmmod nvidia_modeset 2>/dev/null || true
sudo rmmod nvidia 2>/dev/null || true
sleep 1

echo "[*] Setting driver_override to vfio-pci for GPU and audio..."
if [ -e "/sys/bus/pci/devices/$GPU_BDF/driver_override" ]; then
  echo "vfio-pci" | sudo tee /sys/bus/pci/devices/$GPU_BDF/driver_override >/dev/null
else
  echo "[!] driver_override not found for $GPU_BDF"
  exit 1
fi

if [ -e "/sys/bus/pci/devices/$AUDIO_BDF/driver_override" ]; then
  echo "vfio-pci" | sudo tee /sys/bus/pci/devices/$AUDIO_BDF/driver_override >/dev/null
else
  echo "[!] driver_override not found for $AUDIO_BDF"
  exit 1
fi

echo "[*] Unbinding GPU from current driver (if any)..."
if [ -e "/sys/bus/pci/devices/$GPU_BDF/driver/unbind" ]; then
  echo "$GPU_BDF" | sudo tee /sys/bus/pci/devices/$GPU_BDF/driver/unbind 2>/dev/null || true
fi

if [ -e "/sys/bus/pci/devices/$AUDIO_BDF/driver/unbind" ]; then
  echo "$AUDIO_BDF" | sudo tee /sys/bus/pci/devices/$AUDIO_BDF/driver/unbind 2>/dev/null || true
fi

echo "[*] Binding GPU and audio to vfio-pci..."
echo "$GPU_BDF"   | sudo tee /sys/bus/pci/drivers/vfio-pci/bind
echo "$AUDIO_BDF" | sudo tee /sys/bus/pci/drivers/vfio-pci/bind

echo "[*] Restarting display manager (will use Intel iGPU)..."
sudo systemctl start gdm3 || sudo systemctl start lightdm || sudo systemctl start sddm || true

echo "[*] Verifying binding..."
lspci -k | grep -A3 "01:00.0"

echo "[*] Starting VM '$VM_NAME' with GPU passthrough..."
virsh start "$VM_NAME"

echo "[*] Done. VM should now be running with GPU bound to vfio-pci."
