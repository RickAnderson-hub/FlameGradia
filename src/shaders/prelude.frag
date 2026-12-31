in vec2 v_canvas;
in vec3 v_world_h;
in vec2 v_uv;
in vec4 v_seg;
out vec4 frag_color;
uniform vec4 u_clip;
uniform float u_clip_radius;
uniform vec4 u_local_clip;
uniform float u_local_radius;

float aa(float d) {
    return clamp(0.5 - d / max(fwidth(d), 1e-4), 0.0, 1.0);
}

float sd_round_box(vec2 p, vec2 half_size, float r) {
    vec2 q = abs(p) - half_size + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// The size of a pixel comes from the position, measured across the nearest edge. The distance bends at the
// corners of the box, so its fwidth() is too large there and made the last corner of a picture see-through.
float box_mask(vec2 p, vec4 box, float radius) {
    vec2 c = p - (box.xy + box.zw * 0.5);
    vec2 q = abs(c) - box.zw * 0.5 + radius;
    vec2 normal = q.x > 0.0 && q.y > 0.0 ? normalize(q) : q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
    normal *= vec2(c.x < 0.0 ? -1.0 : 1.0, c.y < 0.0 ? -1.0 : 1.0);
    float pixel = abs(dot(normal, dFdx(p))) + abs(dot(normal, dFdy(p)));
    return clamp(0.5 - sd_round_box(c, box.zw * 0.5, radius) / max(pixel, 1e-4), 0.0, 1.0);
}

float clip_mask() {
    vec2 world = v_world_h.xy / v_world_h.z;
    float m = box_mask(world, u_clip, u_clip_radius);
    if (u_local_clip.z > 0.0)
        m *= box_mask(v_canvas, u_local_clip, u_local_radius);
    return m;
}
