"""Small glTF/GLB rig helpers (numpy only): read a GLB, compute rest transforms and add a single-pose animation.

Used by generate_companions.py to build the "Ride" pose of the two rider models (pasul C1).
"""

from __future__ import annotations

import json
import struct
from pathlib import Path

import numpy as np


def read_glb(path: Path) -> tuple[dict, bytearray]:
    data = Path(path).read_bytes()
    jlen = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20 + jlen])
    off = 20 + jlen
    blen = struct.unpack_from("<I", data, off)[0]
    return doc, bytearray(data[off + 8:off + 8 + blen])


def write_glb(path: Path, doc: dict, binary: bytearray) -> None:
    binary.extend(b"\x00" * (-len(binary) % 4))
    doc["buffers"] = [{"byteLength": len(binary)}]
    text = json.dumps(doc, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    total = 12 + 8 + len(text) + 8 + len(binary)
    Path(path).write_bytes(struct.pack("<4sII", b"glTF", 2, total) + struct.pack("<I4s", len(text), b"JSON") + text
                           + struct.pack("<I4s", len(binary), b"BIN\x00") + binary)


def quat_to_mat(q) -> np.ndarray:
    x, y, z, w = q
    return np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
                     [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
                     [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]])


def mat_to_quat(m: np.ndarray) -> np.ndarray:
    t = np.trace(m)
    if t > 0:
        s = 2 * np.sqrt(t + 1)
        q = [(m[2, 1] - m[1, 2]) / s, (m[0, 2] - m[2, 0]) / s, (m[1, 0] - m[0, 1]) / s, s / 4]
    elif m[0, 0] > m[1, 1] and m[0, 0] > m[2, 2]:
        s = 2 * np.sqrt(1 + m[0, 0] - m[1, 1] - m[2, 2])
        q = [s / 4, (m[0, 1] + m[1, 0]) / s, (m[0, 2] + m[2, 0]) / s, (m[2, 1] - m[1, 2]) / s]
    elif m[1, 1] > m[2, 2]:
        s = 2 * np.sqrt(1 + m[1, 1] - m[0, 0] - m[2, 2])
        q = [(m[0, 1] + m[1, 0]) / s, s / 4, (m[1, 2] + m[2, 1]) / s, (m[0, 2] - m[2, 0]) / s]
    else:
        s = 2 * np.sqrt(1 + m[2, 2] - m[0, 0] - m[1, 1])
        q = [(m[0, 2] + m[2, 0]) / s, (m[1, 2] + m[2, 1]) / s, s / 4, (m[1, 0] - m[0, 1]) / s]
    q = np.array(q)
    return q / np.linalg.norm(q)


def unscaled(m3: np.ndarray) -> np.ndarray:
    return m3 / np.linalg.norm(m3, axis=0)


def node_local(node: dict, rotation=None) -> np.ndarray:
    if "matrix" in node:
        return np.array(node["matrix"]).reshape(4, 4).T
    m = np.eye(4)
    s = np.array(node.get("scale", [1, 1, 1]))
    m[:3, :3] = quat_to_mat(node.get("rotation", [0, 0, 0, 1]) if rotation is None else rotation) * s
    m[:3, 3] = node.get("translation", [0, 0, 0])
    return m


class Rig:
    """Node tree of a glTF document; transforms are computed with optional rotation overrides {node index: quaternion}."""

    def __init__(self, doc: dict) -> None:
        self.doc = doc
        self.nodes = doc["nodes"]
        self.parent = {c: i for i, n in enumerate(self.nodes) for c in n.get("children", [])}
        self.by_name = {n.get("name"): i for i, n in enumerate(self.nodes)}

    def world(self, i: int, overrides: dict | None = None) -> np.ndarray:
        overrides = overrides or {}
        chain = []
        while i is not None:
            chain.append(i)
            i = self.parent.get(i)
        m = np.eye(4)
        for k in reversed(chain):
            m = m @ node_local(self.nodes[k], overrides.get(k))
        return m

    def pos(self, name: str, overrides: dict | None = None) -> np.ndarray:
        return self.world(self.by_name[name], overrides)[:3, 3]

    def joints(self) -> list[int]:
        return sorted({j for s in self.doc.get("skins", []) for j in s["joints"]})


def aim(rig: Rig, bone: str, child: str, direction, overrides: dict) -> None:
    """Rotate `bone` so that the vector bone->child points along `direction` (model space). Aim parents before children."""
    i = rig.by_name[bone]
    parent_rot = unscaled(rig.world(rig.parent[i], overrides)[:3, :3])
    cur_rot = unscaled(rig.world(i, overrides)[:3, :3])
    a = rig.pos(child, overrides) - rig.pos(bone, overrides)
    a = a / np.linalg.norm(a)
    b = np.asarray(direction, float)
    b = b / np.linalg.norm(b)
    axis = np.cross(a, b)
    s = np.linalg.norm(axis)
    c = float(np.dot(a, b))
    if s < 1e-9:
        r = np.eye(3)
    else:
        k = axis / s
        kx = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
        r = np.eye(3) + s * kx + (1 - c) * (kx @ kx)
    overrides[i] = mat_to_quat(parent_rot.T @ (r @ cur_rot))


def add_pose_animation(doc: dict, binary: bytearray, name: str, overrides: dict, rig: Rig, seconds: float = 1.0) -> None:
    """Append an animation that keys every joint (rest values, `overrides` replacing the rotation), so no pose of an earlier clip leaks in."""
    def accessor(array: np.ndarray, kind: str) -> int:
        offset = len(binary)
        block = array.astype("<f4").tobytes()
        binary.extend(block)
        binary.extend(b"\x00" * (-len(binary) % 4))
        doc.setdefault("bufferViews", []).append({"buffer": 0, "byteOffset": offset, "byteLength": len(block)})
        acc = {"bufferView": len(doc["bufferViews"]) - 1, "componentType": 5126, "count": len(array), "type": kind}
        if kind == "SCALAR":
            acc.update(min=[float(array.min())], max=[float(array.max())])
        doc.setdefault("accessors", []).append(acc)
        return len(doc["accessors"]) - 1

    times = accessor(np.array([0.0, seconds]), "SCALAR")
    samplers, channels = [], []
    for j in rig.joints():
        node = rig.nodes[j]
        if "matrix" in node:
            continue
        rot = overrides.get(j, np.array(node.get("rotation", [0, 0, 0, 1])))
        for path, kind, value in (("rotation", "VEC4", rot), ("translation", "VEC3", np.array(node.get("translation", [0, 0, 0]))),
                                  ("scale", "VEC3", np.array(node.get("scale", [1, 1, 1])))):
            out = accessor(np.tile(value, (2, 1)), kind)
            samplers.append({"input": times, "output": out, "interpolation": "LINEAR"})
            channels.append({"sampler": len(samplers) - 1, "target": {"node": j, "path": path}})
    doc.setdefault("animations", []).append({"name": name, "samplers": samplers, "channels": channels})
