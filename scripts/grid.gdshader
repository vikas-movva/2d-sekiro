shader_type spatial;
render_mode specular_disabled;
varying vec2 floor_pos;
void vertex(){ floor_pos=VERTEX.xz; }
void fragment(){
	vec2 distance_to_edge=vec2(8.3,7.6)-abs(floor_pos);
	float edge=min(distance_to_edge.x,distance_to_edge.y);
	vec2 grid=abs(fract(floor_pos-0.5)-0.5)/fwidth(floor_pos);
	float line=1.0-smoothstep(0.0,1.0,min(grid.x,grid.y));
	ALBEDO=vec3(0.32,0.34,0.37)+line*0.052;
	if(edge<0.0){ ALBEDO=vec3(0.17,0.18,0.20); }
	else if(edge<0.055){ ALBEDO=vec3(0.56,0.59,0.62); }
}
