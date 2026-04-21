# Hyper-V NAT Switch — Network Setup Documentation

> Illustrative example — swap `192.168.0.0/24` / `192.168.0.1` for whatever
> private range fits your host.

## How It Works

An Internal virtual switch was created in Hyper-V. This switch is isolated from the physical NIC — it exists only between the host and its VMs. Windows' built-in WinNAT service performs Network Address Translation, forwarding outbound traffic from the private VM network through the host's single public IP.

### Traffic flow

1. VM sends traffic to its default gateway (`192.168.0.1`)
2. Host receives it on the virtual NIC (`vEthernet (InternalNAT)`)
3. WinNAT translates the source IP and forwards it out through the host's physical NIC
4. Return traffic is translated back and delivered to the originating VM

## Setup Commands (PowerShell — Run as Administrator)

```powershell
New-VMSwitch -Name "InternalNAT" -SwitchType Internal
New-NetIPAddress -IPAddress 192.168.0.1 -PrefixLength 24 -InterfaceAlias "vEthernet (InternalNAT)"
New-NetNat -Name "InternalNAT" -InternalIPInterfaceAddressPrefix 192.168.0.0/24
```

## VM Network Configuration

Each VM must be attached to the `InternalNAT` switch with a static IP configured manually inside the VM OS:

| Setting         | Value                                 |
| --------------- | ------------------------------------- |
| Switch          | `InternalNAT`                         |
| IP Address      | `192.168.0.x` (any available address) |
| Subnet Mask     | `255.255.255.0`                       |
| Default Gateway | `192.168.0.1`                         |
| DNS             | `8.8.8.8`                             |

## Additional Notes

- The host's physical NIC is never touched — no disconnection risk.
- Only one `NetNat` rule can exist at a time in Windows. Do not create a second.
- VMs can communicate with each other directly over the `192.168.0.0/24` subnet.
- To expose a VM service externally, use port forwarding via `Add-NetNatStaticMapping`.
- Snapshots can be taken via `Checkpoint-VM` and restored via `Restore-VMSnapshot`.
