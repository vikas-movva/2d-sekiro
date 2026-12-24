shader_type spatial;
render_mode specular_disabled;
uniform sampler2D lacquer : source_color, filter_linear_mipmap;
uniform float flash = 0.0;
void fragment(){
	vec3 pigment = texture(lacquer,UV).rgb;
	ALBEDO = pigment;
	float rim = pow(1.0-max(dot(NORMAL,VIEW),0.0),3.0);
	EMISSION = vec3(0.45,0.72,0.83)*rim + vec3(flash)*step(0.75,pigment.b)*step(0.68,pigment.r);
}
void light(){
	float sun = step(0.20,dot(NORMAL,LIGHT)*ATTENUATION);
	DIFFUSE_LIGHT += ALBEDO * mix(0.20,0.96,sun);
}
