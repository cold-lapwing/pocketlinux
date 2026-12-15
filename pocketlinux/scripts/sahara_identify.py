#!/usr/bin/env python3
"""Read-only Sahara identity read.

Talks to a Qualcomm device in EDL (05c6:9008) only far enough to print what the
device announces about itself: HWID / MSM_ID / OEM_ID / MODEL_ID, CPU, PK_HASH
and serial. It never uploads a programmer and never issues a firehose command.

The identity arrives after the host acknowledges the device's HELLO packet, so
exactly one 8-byte HELLO_RESP is sent. A Sahara RESET (0x07) is then attempted so
the device is left in a clean state instead of waiting for image data -- an
abandoned handshake otherwise wedges the session until the phone is replugged.

Never point this script at anything derived from the F300B package; it is a
read-only tool and only reports what the attached unit claims.
"""
import struct
import sys

import usb.core
import usb.util

CMD = {
    0x01: "HELLO",
    0x02: "HELLO_RESP",
    0x03: "READ_DATA",
    0x04: "END_IMAGE_TX",
    0x05: "DONE",
    0x06: "DONE_RESP",
    0x07: "RESET",
    0x08: "RESET_RESP",
    0x09: "MEM_DEBUG",
    0x0A: "MEM_DEBUG_RESP",
    0x0B: "READ_MEM",
    0x0C: "READ_MEM_RESP",
    0x0D: "CMD_READY",
    0x0E: "CMD_SWITCH_MODE",
    0x0F: "CMD_EXEC",
    0x10: "CMD_EXEC_RESP",
    0x11: "CMD_EXEC_DATA",
    0x12: "CMD_SWITCH_MODE_RESP",
}
MODE = {0x00: "IMAGE_TX_PENDING", 0x01: "IMAGE_TX_COMPLETE", 0x02: "IMAGE_TX", 0x03: "COMMAND"}


def read_packet(dev, ep_in, timeout=5000):
    buf = bytes(dev.read(ep_in, 4096, timeout=timeout))
    if len(buf) < 8:
        raise SystemExit(f"short read: {len(buf)} bytes: {buf.hex()}")
    cmd, length = struct.unpack("<II", buf[:8])
    return cmd, buf[8 : 8 + length]


def main():
    dev = usb.core.find(idVendor=0x05C6, idProduct=0x9008)
    if dev is None:
        raise SystemExit("no 05c6:9008 device present")

    cfg = dev.get_active_configuration()
    intf = cfg[(0, 0)]
    ep_in = usb.util.find_descriptor(
        intf, custom_match=lambda e: usb.util.endpoint_direction(e.bEndpointAddress) == usb.util.ENDPOINT_IN
    )
    ep_out = usb.util.find_descriptor(
        intf, custom_match=lambda e: usb.util.endpoint_direction(e.bEndpointAddress) == usb.util.ENDPOINT_OUT
    )

    # qcserial/option grabs this interface and creates /dev/ttyUSB0, which makes
    # it busy for libusb. Detaching is host-side only.
    try:
        if dev.is_kernel_driver_active(0):
            dev.detach_kernel_driver(0)
    except Exception:  # noqa: BLE001 - driver may not be bound
        pass
    try:
        usb.util.claim_interface(dev, 0)
    except usb.core.USBError as e:
        raise SystemExit(f"claim_interface failed: {e} (another process may hold the device)")

    cmd, payload = read_packet(dev, ep_in)
    if cmd != 0x01:
        raise SystemExit(f"expected HELLO, got 0x{cmd:02x} ({CMD.get(cmd, '?')}): {payload.hex()}")
    if len(payload) >= 16:
        version, version_min, max_cmd_len, mode = struct.unpack("<IIII", payload[:16])
        print(f"HELLO version={version:#x} min={version_min:#x} max_cmd_len={max_cmd_len} mode={mode:#x} ({MODE.get(mode, 'unknown')})")

    dev.write(ep_out, struct.pack("<II", 0x02, 0), timeout=5000)

    rc = 1
    try:
        while True:
            cmd, payload = read_packet(dev, ep_in, timeout=10000)
            name = CMD.get(cmd, "UNKNOWN")
            print(f"<- {name} (0x{cmd:02x}) len={len(payload)}")
            if cmd == 0x10:  # CMD_EXEC_RESP: fused identity
                if len(payload) >= 44:
                    msm_id, oem_id, model_id = struct.unpack("<III", payload[:12])
                    pk_hash = payload[12:44]
                    print(f"MSM_ID   = 0x{msm_id:08x}")
                    print(f"OEM_ID   = 0x{oem_id:08x}")
                    print(f"MODEL_ID = 0x{model_id:08x}")
                    print(f"PK_HASH  = {pk_hash.hex()}")
                    if len(payload) >= 60:
                        print(f"serial   = {struct.unpack('<IIII', payload[44:60])}")
                else:
                    print(f"raw: {payload.hex()}")
                rc = 0
                break
            if cmd == 0x03:
                image_id, offset, length = struct.unpack("<III", payload[:12])
                print(f"device asks for image_id={image_id:#x} offset={offset} length={length}; not sending one")
                rc = 0
                break
            if cmd in (0x05, 0x06):
                break
            if cmd == 0x0D:  # CMD_READY -> switch to command mode
                dev.write(ep_out, struct.pack("<II", 0x0E, 8) + struct.pack("<I", 0x0C), timeout=5000)
                continue
            rc = 0
            break
    finally:
        # Leave the device in a defined state rather than hanging in Sahara.
        try:
            dev.write(ep_out, struct.pack("<II", 0x07, 0), timeout=5000)
            print("sent Sahara RESET")
        except usb.core.USBError:
            pass
        usb.util.release_interface(dev, 0)
    return rc


if __name__ == "__main__":
    sys.exit(main())
