// Lo común de las dos pasadas de debajo del agua (`bajo_agua` y `bajo_agua_tinte`): cuántos metros de agua
// hay hasta lo que se ve en este píxel. Negativo si el píxel está fuera del agua.

uniform sampler2D hondura : hint_depth_texture, filter_nearest, repeat_disable;
uniform float vista = 18.0;
uniform float ola_y = 0.0;              // altura de la lámina en la cámara (mundo)
uniform vec3 ola_n = vec3(0.0, 1.0, 0.0);   // y su normal
uniform vec3 color_niebla : source_color = vec3(0.13, 0.36, 0.42);
uniform vec3 luz = vec3(1.0);           // la del día, la pone `BajoAgua`

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float agua_hasta(vec2 uv, vec3 ojo, mat4 inv_proy, mat4 inv_vista, out vec3 rayo) {
	vec4 cerca = inv_proy * vec4(uv * 2.0 - 1.0, 1.0, 1.0);
	vec3 pc = (inv_vista * vec4(cerca.xyz / cerca.w, 1.0)).xyz;
	rayo = normalize(pc - ojo);
	float bajo = dot(vec3(ojo.x, ola_y, ojo.z) - pc, ola_n);   // metros bajo la lámina en este píxel
	if (bajo <= 0.0) {
		return -1.0;
	}
	float z = textureLod(hondura, uv, 0.0).r;
	float d = 1e6;
	if (z > 0.0) {
		vec4 v = inv_proy * vec4(uv * 2.0 - 1.0, z, 1.0);
		d = length(v.xyz / v.w);
	}
	float sube = dot(rayo, ola_n);
	if (sube > 1e-3) {
		d = min(d, bajo / sube);
	}
	return d;
}
