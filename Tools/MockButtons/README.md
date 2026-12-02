# MockButtons

A fake OpenBikeControl handlebar remote that runs on a Mac. Use it to test suffer.online's "Handlebar buttons" inside EZ BLE without hardware.

```bash
Tools/MockButtons/build.sh
open Tools/MockButtons/build/MockButtons.app --stdout /tmp/mockbuttons.log --stderr /tmp/mockbuttons.log --args /tmp/mockbuttons.cmd
echo harder >> /tmp/mockbuttons.cmd    # harder easier next previous pause resume erg, raw <hex>, quit
```

On first run, macOS asks for Bluetooth permission. In suffer.online, pair it as **EZ Mock Buttons**. The log shows subscriptions, the app info the page writes, and haptic commands.
