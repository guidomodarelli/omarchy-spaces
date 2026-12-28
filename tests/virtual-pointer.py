"""Conecta un puntero virtual al compositor de prueba y lo mantiene abierto.

Sin un puntero, el asiento no lo anuncia y ninguna aplicación recibe sus
eventos, aunque Hyprland mueva el cursor. Habla el protocolo de Wayland directo
para no sumar una dependencia.
"""
import os
import socket
import struct
import sys

MANAGER = "zwlr_virtual_pointer_manager_v1"
DISPLAY, REGISTRY, SYNC, MANAGER_ID, POINTER = range(1, 6)
GLOBAL_EVENT, DONE_EVENT = 0, 0


def text(value):
    data = value.encode() + b"\0"
    return struct.pack("=I", len(data)) + data + b"\0" * (-len(data) % 4)


def main():
    if os.environ.get("SPACES_TEST_SESSION") != "private":
        sys.exit("virtual-pointer.py: solo se puede usar en la sesión privada de pruebas.")
    connection = socket.socket(socket.AF_UNIX)
    connection.connect(os.path.join(os.environ["XDG_RUNTIME_DIR"], os.environ["WAYLAND_DISPLAY"]))
    stream = connection.makefile("rb")

    def request(target, opcode, payload=b""):
        connection.sendall(struct.pack("=IHH", target, opcode, 8 + len(payload)) + payload)

    def event():
        target, opcode, size = struct.unpack("=IHH", stream.read(8))
        return target, opcode, stream.read(size - 8)

    request(DISPLAY, 1, struct.pack("=I", REGISTRY))
    request(DISPLAY, 0, struct.pack("=I", SYNC))
    manager_name = None
    while True:
        target, opcode, payload = event()
        if target == SYNC and opcode == DONE_EVENT:
            break
        if target == REGISTRY and opcode == GLOBAL_EVENT:
            name, length = struct.unpack_from("=II", payload)
            if payload[8:8 + length - 1].decode() == MANAGER:
                manager_name = name
    if manager_name is None:
        sys.exit(f"virtual-pointer.py: el compositor no ofrece {MANAGER}.")
    request(REGISTRY, 0, struct.pack("=I", manager_name) + text(MANAGER) + struct.pack("=II", 1, MANAGER_ID))
    request(MANAGER_ID, 0, struct.pack("=II", 0, POINTER))
    # El puntero existe mientras la conexión siga abierta.
    while connection.recv(4096):
        pass


main()
