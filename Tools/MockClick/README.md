# MockClick

A fake Zwift Click V2 pod that runs on a Mac. Use it to test EZ BLE's Click support without hardware. macOS can't advertise Zwift's company ID, so EZ BLE finds it by its "Zwift Click" name.

```bash
Tools/MockClick/build.sh
open Tools/MockClick/build/MockClick.app --stdout /tmp/mockclick.log --stderr /tmp/mockclick.log --args /tmp/mockclick.cmd
echo "tap B" >> /tmp/mockclick.cmd    # tap/hold <A|B|Y|Z|PLUS|UP|DOWN|LEFT|RIGHT|MINUS>, release, challenge, quit
```

The log shows what EZ BLE writes: the handshake, RideOn keepalives, acks and the 0x18 reset.
