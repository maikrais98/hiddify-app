#include <flutter/runtime_effect.glsl>
uniform vec2 size;
uniform float time;
uniform float orbit;
uniform vec2 focus;
uniform vec2 center;
uniform float radius;
uniform vec3 weights;
uniform sampler2D art;
uniform sampler2D pendingArt;
uniform sampler2D connectedArt;
out vec4 fragColor;
const float pi=3.14159265359;
void main(){
  vec2 p=FlutterFragCoord().xy;
  vec2 uv=p/size;
  if(orbit<0.5){
    // The pending wave travels further. Keep the feather fixed in the viewport.
    float energy=mix(0.52,1.0,weights.g);
    float w=sin(time+uv.x*5.2+uv.y*1.6);
    float v=sin(time*2.0-uv.x*3.2+uv.y*3.0);
    vec2 sampleUV=uv;
    sampleUV.y+=energy*(w*0.039+v*0.021)*sin(pi*uv.y);
    sampleUV.x+=energy*0.028*sin(time+uv.y*4.0)*sin(pi*uv.x);
    vec4 wave=texture(art,sampleUV)*weights.r
             +texture(pendingArt,sampleUV)*weights.g
             +texture(connectedArt,sampleUV)*weights.b;
    fragColor=wave*(smoothstep(0.0,0.22,uv.y)*(1.0-smoothstep(0.83,1.0,uv.y)));
  }else{
  vec2 q=(p-center)*vec2(1.0,-1.0)/radius;
  float r=length(q);
  float edge=(1.0-r)*radius;
  vec3 bg=vec3(0.012,0.027,0.039);
  vec3 mint=vec3(0.23,0.98,0.75);
  vec3 c=bg;
  if(edge>=0.0){
    // Orthographic ray/sphere intersection, rotated from camera space to lon/lat.
    float z=sqrt(max(0.0,1.0-dot(q,q)));
    float north=sin(focus.y)*z+cos(focus.y)*q.y;
    float lon=focus.x+atan(q.x,cos(focus.y)*z-sin(focus.y)*q.y);
    float lat=asin(clamp(north,-1.0,1.0));
    vec2 geo=vec2(fract(0.5+lon/(2.0*pi)),0.5-lat/pi);
    float land=texture(art,geo).r;
    vec2 cell=fract(geo*vec2(720.0,360.0))-0.5;
    float dots=1.0-smoothstep(0.21,0.43,length(cell));
    vec2 grid=abs(fract(geo*vec2(36.0,18.0)+0.5)-0.5);
    float wire=1.0-smoothstep(0.0,0.013,min(grid.x,grid.y));
    float light=0.53+0.38*z+0.09*sin(lon*2.0+time);
    c=mix(vec3(0.014,0.075,0.11),vec3(0.045,0.18,0.27),1.0-z);
    c+=light*(mint*land*(0.12+0.35*dots)+vec3(0.07,0.11,0.13)*wire);
  }
  c+=mint*(0.30*exp(-abs(edge)*0.065)+0.57*exp(-abs(edge)*0.6));
  fragColor=vec4(mix(c,bg,smoothstep(0.76,1.0,uv.y)),1.0);
}
}
