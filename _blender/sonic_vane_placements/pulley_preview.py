# SPDX-License-Identifier: GPL-3.0-or-later

from math import cos, isclose, pi, radians, sin

import blf
import bpy
from bpy_extras.view3d_utils import location_3d_to_region_2d
from mathutils import Matrix, Vector

from .camera_preview import ring_lines

REST_COLOR = (0.12, 1.0, 0.96, 1.0)


def rest_degrees(p):
    limit = p.pulley_swing_limit if p.pulley_swing_enabled else 180.0
    return max(-limit, min(limit, p.pulley_resting_rotation))


def rest_direction(p):
    return p.pulley_resting_direction if p.pulley_swing_enabled and p.pulley_free_swing else 0.0


def rest_basis(angle, direction):
    return Matrix.Rotation(radians(direction), 3, 'Z') @ Matrix.Rotation(radians(angle), 3, 'X')


def rest_label(p):
    angle = rest_degrees(p)
    suffix = " (limited)" if angle != p.pulley_resting_rotation else ""
    heading = f"   Direction {rest_direction(p):.1f}°" if p.pulley_swing_enabled and p.pulley_free_swing else ""
    return f"Rest {angle:.1f}°{suffix}{heading}"


def draw_label():
    context = bpy.context
    obj = context.object
    if not obj or obj.sonic_vane_placement.kind != "pulley" or not obj.sonic_vane_show_size_guide:
        return
    if not context.region_data or not context.space_data.overlay.show_overlays or not obj.visible_get():
        return
    p = obj.sonic_vane_placement
    world = obj.evaluated_get(context.evaluated_depsgraph_get()).matrix_world
    half_basis = rest_basis(rest_degrees(p) * 0.5, rest_direction(p))
    point = world.translation - world.to_quaternion() @ half_basis.col[2] * (p.pulley_rest_length * 0.4)
    pixel = location_3d_to_region_2d(context.region, context.region_data, point)
    if pixel is None:
        return
    scale = context.preferences.system.ui_scale
    blf.size(0, round(14 * scale))
    blf.enable(0, blf.SHADOW)
    blf.shadow(0, 3, 0, 0, 0, 1)
    blf.color(0, *REST_COLOR)
    blf.position(0, pixel.x + 8 * scale, pixel.y, 0)
    blf.draw(0, rest_label(p))
    blf.disable(0, blf.SHADOW)


def preset_accessors(fields):
    options = fields["pulley_preset"]["options"]
    defaults = {key: field["default"] for key, field in fields.items() if field.get("preset_field")}

    def values(option):
        for key, default in defaults.items():
            yield key, option["overrides"].get(fields[key]["target_property"], default)

    def current(placement):
        for option in options.values():
            if "overrides" not in option:
                continue
            for key, expected in values(option):
                actual = getattr(placement, key)
                if actual != expected and not (isinstance(actual, float) and isclose(actual, expected, abs_tol=1e-5)):
                    break
            else:
                return option["value"]
        return options["custom"]["value"]

    def apply(placement, index):
        for option in options.values():
            if option["value"] == index and "overrides" in option:
                for key, value in values(option):
                    setattr(placement, key, value)
                break

    return current, apply


def sync_model(placement, _context=None):
    obj = placement.id_data
    if placement.kind != "pulley" or obj.type != "MESH" or not obj.is_editable:
        return
    mesh = obj.data
    if "pulley_slot" not in mesh or obj.mode != "OBJECT":
        return
    length = placement.pulley_rest_length
    delta = length - mesh["pulley_length"]
    angle = rest_degrees(placement)
    previous = mesh.get("pulley_angle", 0.0)
    direction = rest_direction(placement)
    old_direction = mesh.get("pulley_direction", 0.0)
    if delta or angle != previous or direction != old_direction:
        if mesh.users > 1 or not mesh.is_editable:
            obj.data = mesh.copy()
            mesh = obj.data
        travel = mesh.attributes["pulley_travel"].data
        basis = rest_basis(angle, direction)
        rotation = basis @ rest_basis(previous, old_direction).transposed()
        extension = -basis.col[2] * delta
        moving = {i for face in mesh.polygons if face.material_index >= mesh["pulley_slot"] - 1 for i in face.vertices}
        for i in moving:
            vertex = mesh.vertices[i]
            vertex.co = rotation @ vertex.co + extension * travel[i].value
        mesh["pulley_length"] = length
        mesh["pulley_angle"] = angle
        mesh["pulley_direction"] = direction
        mesh.update()
    slot = obj.material_slots[mesh["pulley_slot"]]
    link = "OBJECT" if placement.pulley_swing_enabled else "DATA"
    if slot.link != link:
        slot.link = link
    if link == "OBJECT" and slot.material != mesh.materials[mesh["pulley_blue"]]:
        slot.material = mesh.materials[mesh["pulley_blue"]]


def arrow(start, end, side, size=0.7):
    stem = (end - start).normalized() * size
    wing = side * (size * 0.48)
    return [start, end, end, end - stem + wing, end, end - stem - wing]


def guides(p, origin, rotation):
    x, y, up = (rotation @ Vector(axis) for axis in ((1, 0, 0), (0, 1, 0), (0, 0, 1)))
    length = p.pulley_rest_length
    direction = radians(rest_direction(p))
    x, y = x * cos(direction) + y * sin(direction), y * cos(direction) - x * sin(direction)
    base_y, base_up = y, up
    angle = radians(rest_degrees(p))
    if p.pulley_swing_enabled and p.pulley_free_swing:
        radius = min(length * 0.25, 5.0)
        yield arrow(origin, origin + y * radius, x, radius * 0.3), REST_COLOR
    y, up = y * cos(angle) + up * sin(angle), up * cos(angle) - y * sin(angle)
    grip = origin - up * length
    if angle:
        radius = length * 0.4
        arc = [origin, origin - base_up * radius, origin, grip]
        previous = origin - base_up * radius
        for i in range(1, 37):
            a = angle * i / 36
            point = origin + (base_y * sin(a) - base_up * cos(a)) * radius
            arc.extend((previous, point))
            previous = point
        yield arc, REST_COLOR
    low = grip - y * 0.7
    high = grip + y * 0.7
    bounds = ring_lines(low, 0.55, (x, up)) + ring_lines(high, 0.55, (x, up))
    for side in (x, -x, up, -up):
        bounds.extend((low + side * 0.55, high + side * 0.55))
        for center, sign in ((low, -1), (high, 1)):
            previous = center + side * 0.55
            for i in range(1, 9):
                angle = i * pi / 16
                point = center + (side * cos(angle) + y * sign * sin(angle)) * 0.55
                bounds.extend((previous, point))
                previous = point
    yield bounds, (0.35, 1.0, 0.52, 1.0) if p.pulley_active else (0.5, 0.5, 0.5, 1.0)
    if p.pulley_swing_enabled:
        y, up = base_y, base_up
        limit = radians(p.pulley_swing_limit)
        arcs = []
        drive = []
        for axis in ((y, x) if p.pulley_free_swing else (y,)):
            def point(a):
                return origin + (axis * sin(a) - up * cos(a)) * length
            for i in range(72):
                arcs.extend((point(limit * (i / 36 - 1)), point(limit * ((i + 1) / 36 - 1))))
            if limit < pi:
                arcs.extend((point(-limit), origin, origin, point(limit)))
            if not p.pulley_free_swing and p.pulley_motor != "off":
                for sign in ((1, -1) if p.pulley_rotation_direction == "entry" else
                             (-1,) if p.pulley_rotation_direction == "reverse" else (1,)):
                    a = sign * min(limit * 0.75, pi / 3)
                    drive.extend(arrow(point(a * 0.7), point(a), axis * sin(a) - up * cos(a), 1.2))
        if p.pulley_free_swing:
            a = min(limit, pi / 2)
            arcs.extend(ring_lines(origin - up * (length * cos(a)), length * sin(a), (x, y)))
        yield arcs, (0.08, 0.5, 1.0, 1.0)
        if drive:
            yield drive, (1.0, 0.32, 0.04, 1.0)
        y, up = base_y * cos(angle) + base_up * sin(angle), base_up * cos(angle) - base_y * sin(angle)
    stop = min(length, p.pulley_minimum_length + p.pulley_compression_distance)
    top = origin - up * stop
    if (p.pulley_retraction_speed or p.pulley_reel_speed) and stop < length:
        path = arrow(grip + x, top + x, y)
        path.extend(ring_lines(top, 0.8, (x, y)))
        if p.pulley_reel_speed:
            path.extend(arrow(top - x, grip - x, y))
        elif p.pulley_auto_release:
            path.extend(arrow(top, origin + up * 2, x))
        yield path, (1.0, 0.78, 0.12, 1.0)
    for start, travel in ((grip, -p.pulley_maximum_stretch),
                          (top, max(0, stop - p.pulley_minimum_length) if p.pulley_retraction_speed else 0)):
        if travel:
            end = start + up * travel
            yield [start, end] + ring_lines(end, 0.8, (x, y)), (0.88, 0.26, 1.0, 1.0)
    if p.pulley_break_speed or p.pulley_break_time:
        center = grip + up * 2.5
        yield [center - x - up, center + x + up, center + x - up, center - x + up], (1, 0.09, 0.03, 1)
