// The black hole: each pixel's light ray is bent step by step around a mass at the origin.
{
const c=document.getElementById('hole3'),gl=c.getContext('webgl',{antialias:false,powerPreference:'high-performance'});
const FS=`precision highp float;uniform vec2 R;uniform float T;uniform vec2 M;uniform float Z;
float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}
float noise(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+vec2(1,1)),f.x),f.y);}
vec4 disc(vec3 p){float r=length(p.xz),a=atan(p.z,p.x);if(r<2.7||r>11.)return vec4(0);
 float w=a+T*2.2/pow(r,1.5)*1.6;vec2 q=vec2(cos(w),sin(w));
 float n=noise(vec2(r*5.,0.)+q*1.5)*.5+noise(vec2(r*13.,7.)+q*3.)*.32+noise(vec2(r*31.,3.)+q*5.)*.18;
 float d=smoothstep(2.7,3.3,r)*pow(1.-smoothstep(3.,11.,r),1.5)*(.25+1.5*n*n*2.);
 float v=-p.x/r*(.75/sqrt(r/2.7));float beam=pow(1.+v*.62,3.);
 vec3 hot=mix(vec3(1.,.27,.2),vec3(.36,.55,1.),smoothstep(-.42,.42,v));hot=mix(hot,vec3(1.),clamp(1.5-r*.25,0.,.85));
 return vec4(hot*d*beam*2.1,clamp(d*1.4,0.,.94));}
void main(){vec2 u=(gl_FragCoord.xy-.5*R)/min(R.y,R.x*1.15);float wide=R.x/R.y;u-=wide<1.?vec2(0.,.165+.3*(1./wide-1.)):vec2(min(.46,wide*.215)*smoothstep(1.,1.4,wide),.05);u*=1.06;u*=1.-.45*Z;float tilt=.16+M.y*.07,ya=M.x*.16;
 vec3 o=vec3(0.,sin(tilt)*19.,-cos(tilt)*19.),f=normalize(-o),s=normalize(cross(vec3(.22,1,0),f)),t=cross(f,s);
 o.xz=mat2(cos(ya),-sin(ya),sin(ya),cos(ya))*o.xz;f=normalize(-o);s=normalize(cross(vec3(.22,1.,0.),f));t=cross(f,s);
 vec3 v=normalize(f*1.25+u.x*s+u.y*t),p=o+v*9.,h=cross(p,v);float h2=dot(h,h),al=1.;vec3 col=vec3(0);bool fell=false;
 for(int i=0;i<130;i++){float r=length(p);if(r<1.){fell=true;break;}if(r>24.)break;float dt=clamp(r*.09,.05,.7);v+=-1.5*h2*p/pow(r,5.)*dt;vec3 n=p+v*dt;
  if(p.y*n.y<0.){vec4 d=disc(mix(p,n,p.y/(p.y-n.y)));col+=d.rgb*al;al*=1.-d.a;if(al<.03)break;}p=n;}
 if(!fell){vec3 d=normalize(v);vec2 g=vec2(atan(d.z,d.x)*70.,d.y*110.);float k=hash(floor(g));vec2 z=fract(g)-.5;col+=al*step(.985,k)*smoothstep(.22,0.,length(z))*(k-.985)*50.;}
 col=1.-exp(-col*1.25);col+=(hash(gl_FragCoord.xy+T)-.5)*.018;gl_FragColor=vec4(max(col,vec3(.0196,.0196,.0235)),1.);}`;
if(gl){
 const mk=(t,s)=>{const o=gl.createShader(t);gl.shaderSource(o,s);gl.compileShader(o);if(!gl.getShaderParameter(o,gl.COMPILE_STATUS))console.error(gl.getShaderInfoLog(o));return o};
 const P=gl.createProgram();gl.attachShader(P,mk(gl.VERTEX_SHADER,'attribute vec2 p;void main(){gl_Position=vec4(p,0,1);}'));gl.attachShader(P,mk(gl.FRAGMENT_SHADER,FS));gl.linkProgram(P);
 if(!gl.getProgramParameter(P,gl.LINK_STATUS))c.hidden=true;else{
 gl.useProgram(P);gl.bindBuffer(gl.ARRAY_BUFFER,gl.createBuffer());gl.bufferData(gl.ARRAY_BUFFER,new Float32Array([-1,-1,3,-1,-1,3]),gl.STATIC_DRAW);gl.enableVertexAttribArray(0);gl.bindAttribLocation(P,0,'p');gl.vertexAttribPointer(gl.getAttribLocation(P,'p'),2,gl.FLOAT,false,0,0);
 const U=n=>gl.getUniformLocation(P,n),uR=U('R'),uT=U('T'),uM=U('M'),uZ=U('Z'),still=matchMedia('(prefers-reduced-motion:reduce)').matches;
 let q=Math.min(devicePixelRatio||1,1.5),on=true,last=0,slow=0,mx=0,my=0,x=0,y=0,raf=0;
 const size=()=>{const r=c.getBoundingClientRect();if(!r.width)return;const k=q*Math.min(1,1500/(r.width*q));c.width=r.width*k;c.height=r.height*k;gl.viewport(0,0,c.width,c.height)};
 const paint=n=>{gl.uniform2f(uR,c.width,c.height);gl.uniform1f(uT,20+n/1000);gl.uniform2f(uM,x,y);gl.uniform1f(uZ,still?0:Math.min(1,Math.max(0,scrollY/innerHeight)));gl.drawArrays(gl.TRIANGLES,0,3)};
 const loop=n=>{raf=0;if(!on||document.hidden)return;if(n-last>=30){const gap=n-last;last=n;if(gap>60&&gap<1000&&++slow>6&&q>.4){q*=.75;slow=0;size()}x+=(mx-x)*.05;y+=(my-y)*.05;paint(n)}raf=requestAnimationFrame(loop)};
 const wake=()=>{if(still)paint(0);else if(!raf)raf=requestAnimationFrame(loop)};
 addEventListener('pointermove',e=>{mx=e.clientX/innerWidth*2-1;my=e.clientY/innerHeight*2-1},{passive:true});
 document.addEventListener('visibilitychange',wake);
 const io=new IntersectionObserver(e=>{on=e.at(-1).isIntersecting;if(on)wake()});io.observe(c);const rs=new ResizeObserver(()=>{size();paint(still?0:last);wake()});rs.observe(c);
 }}else c.hidden=true;
}
