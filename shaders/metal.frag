#include <flutter/runtime_effect.glsl>
uniform vec2 size;
uniform vec2 point;
uniform vec2 origin;
uniform float time;
uniform float heat;
uniform float titanium;
out vec4 fragColor;

void main() {
  vec2 p = (FlutterFragCoord().xy - size * .5) * 2.0 / size.y;
  float edge = max(0.0, size.x / size.y - 1.0);
  vec2 cap = vec2(p.x - clamp(p.x,-edge,edge),p.y);
  float r = min(1.0,length(cap));
  vec2 uv = vec2(p.x*.23,.16*sin(2.1*p.x+p.y*1.6)+.09*cos(3.0*p.y-p.x))
            +cap*(.34+1.85*pow(r,4.0));
  vec2 delta=p-origin;
  float d=length(delta);
  float q=d-time*7.6;
  uv += delta*.64*sin(q*8.0)*exp(-q*q*1.6)*max(0.0,1.0-time/1.12)/(d+.06);
  float phase=heat*(point.x*.38+.5);
  float shine=heat*exp(-dot(p-point,p-point)*1.6);
  float s=uv.y+.24*sin(uv.x*3.2+phase+uv.y*1.3)+.19*cos(uv.x*5.2-uv.y*2.0-phase)+.16*point.y*heat+.22*shine;
  float band=cos(5.3*s+.68*sin(uv.x*4.0+phase));
  float strip=cos(8.0*uv.x-3.0*s+phase);
  float glint=pow(max(0.0,strip),12.0);
  float rim=pow(r,12.0);
  float light=128.0+93.0*band/(.32+abs(band))+47.0*strip+72.0*glint+66.0*shine+rim*70.0;
  float l=mix(186.0+36.0*band+27.0*strip+35.0*glint+40.0*shine+rim*55.0,
              17.0+.29*light+glint*62.0+rim*86.0,titanium);
  float center=exp(-pow(abs(p.x)/max(.6,edge),6.0)-pow(abs(p.y)/.64,4.0));
  l=mix(l,mix(222.0,32.0,titanium),center*mix(.45,.82,titanium));
  fragColor=vec4(clamp((vec3(l)+vec3(-5.0,0.0,9.0))/255.0,0.0,1.0),1.0);
}
