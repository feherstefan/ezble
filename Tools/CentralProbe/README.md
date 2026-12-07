# CentralProbe

A Bluetooth central on a Mac: the other side of EZ BLE's **Advertise from this iPhone** (Dev → tools drawer → Virtual → a device). It finds a device by name (or by the Heart Rate service), connects, reads every readable characteristic, subscribes to the rest and logs what arrives.

```bash
Tools/CentralProbe/build.sh
open Tools/CentralProbe/build/CentralProbe.app --stdout /tmp/probe.log --stderr /tmp/probe.log --args "Virtual HR strap" 300
tail -f /tmp/probe.log
```

Allow Bluetooth for CentralProbe when macOS asks. Every rebuild asks again, because the ad-hoc signature changes. It connects once per run, so restart it for each test. You'll also see the iPhone's own services (Device Information, Battery, Current Time, Continuity) next to the virtual device's.
