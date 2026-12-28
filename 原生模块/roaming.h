// Outskirts of one expedition. The clock selects a position on a short,
// exclusive walk through contiguous cells. No scene nodes or per-tick physics
// for the thousands of walkers outside the colony's observation range.
struct Outskirts {
 // A tile has four half-tile lanes. Each path owns its vertices exclusively.
 // Distinct, non-intersecting orthogonal segments are at least .50 apart.
 // With both displacements the minimum separation is .40 (diameter .34).
 static constexpr int SIDE=2*N, SLOTS=4*L;
 static int ground(int lane){return (lane/SIDE/2)*N+(lane%SIDE)/2;}
 static Vec point(int lane){return {(lane%SIDE)*.5f+.25f,(lane/SIDE)*.5f+.25f};}
 template<class F> static void adjacent(int i,F visit){
  if(i>=SIDE)visit(i-SIDE);
  if(i%SIDE<SIDE-1)visit(i+1);
  if(i<SLOTS-SIDE)visit(i+SIDE);
  if(i%SIDE)visit(i-1);
 }
 struct Trail {
  int cell[6]={}, length=0, kind=0;
  Vec offset_xy;
  float pace=0, rest=0, offset=0;
 };
 struct Pose {Vec p; int face; float path; bool walking;};
 std::vector<Trail> trails;
 std::vector<int> owner,watch,draw,queue;
 std::vector<uint8_t> solid,alert;
 PackedByteArray gone;
 static int tile(Vec p){return int(p.y)*N+int(p.x);}
 static float radius(int i){return (center(i)-Vec{N*.5f,N*.5f}).length();}
 // Each route keeps the same type for its entire life. Distance is
 // measured from the city hall to the initial cell centre, not to a relay.
 // Percentages are per thousand: runner, brute, witch, spitter, ironclad.
 static int strain(float distance,uint32_t roll){
  static constexpr int odds[][5]={
   {0,0,0,0,0}, {40,0,0,0,0}, {75,25,0,0,0},
   {110,45,0,20,5}, {140,65,10,35,30},
   {160,100,30,60,80}, {180,125,55,90,110}};
  int band=std::clamp(int(distance/16)-1,0,6);
  int value=int(roll%1000);
  for(int k=0;k<5;++k)if((value-=odds[band][k])<0)return k+1;
  return 0;
 }
 static Pose sample(const Trail &t,double clock){
  const int last=t.length-1;
  const float stride=.5f/t.pace;
  const float lap=last*stride+t.rest;
  double time=clock+t.offset;
  int pass=int(time/lap);
  float along=std::min(float(last),float(time-pass*double(lap))*(2*t.pace));
  int k=std::min(int(along),last-1);
  int a=pass%2?last-k:k, b=a+(pass%2?-1:1);
  Vec from=point(t.cell[a]),dir=point(t.cell[b])-from;
  return {from+dir*(along-k)+t.offset_xy,facing(dir),.5f*(pass*last+along),along<last};
 }
 // Seed order and local habitat patches use different hashes. Leave a belt
 // around every wave entrance so even the densest formation can deploy.
 void seed(const PackedByteArray &land,const PackedInt32Array &rects,uint32_t key,int sight){
  trails.clear();draw.clear();watch.clear();
  owner.assign(SLOTS,-1);solid.resize(L);alert.assign(L,0);
  std::vector<uint8_t> reserve(L,0);
  for(int i=0;i<L;++i)solid[i]=land[i]>=2;
  for(int j=0;j<rects.size();j+=4){
   for(int y=std::max(0,rects[j+1]-2);y<std::min(N,rects[j+1]+rects[j+3]+2);y++)
    for(int x=std::max(0,rects[j]-2);x<std::min(N,rects[j]+rects[j+2]+2);x++)reserve[y*N+x]=1;
  }
  std::vector<int> roots;
  for(int i=0;i<SLOTS;++i){
   int at=ground(i);
   float d=radius(at);
   if(solid[at]||reserve[at]||d<sight-1){owner[i]=-2;continue;}
   if(d<=sight)continue;
   // Pockets of higher density separated by winding, less crowded ground.
   int x=at%N,y=at/N;
   int patch=(x+int((mix(key+y/4)>>20)%3))/9+32*((y+int((mix(key+x/4)>>16)%3))/9);
   float clump=((mix(key+patch*311u)>>8)&255)/255.f;
   float density=.05f+.36f*std::clamp((d-sight)/10.f,0.f,1.f)
                        +.46f*std::clamp((d-sight)/60.f,0.f,1.f);
   density*=clump<.17f?.16f:.52f+1.12f*clump;
   if((mix(key^uint32_t(i*97))&65535u)<density*65536.f)roots.push_back(i);
  }
  for(int i=int(roots.size())-1;i>0;--i)std::swap(roots[i],roots[mix(key+uint32_t(i))%(i+1)]);
  for(int start:roots){
   if(owner[start]!=-1)continue;
   uint32_t salt=mix(key+uint32_t(start)*7919u);
   int id=int(trails.size());
   Trail t;t.cell[t.length++]=start;owner[start]=id;
   bool rim=radius(ground(start))<=sight+4;
   t.offset_xy={((salt&255)/255.f-.5f)*.10f,(((salt>>8)&255)/255.f-.5f)*.10f};
   int count=2+int(salt%4);
   while(t.length<count){
    int end=t.cell[t.length-1],to=-1;
    float best=-1;
    adjacent(end,[&](int i){
     if(owner[i]!=-1)return;
     float score=float(mix(salt+i)&255u);
     if(t.length>1&&i-end==end-t.cell[t.length-2])score+=62;
     if(score>best){to=i;best=score;}
    });
    if(to<0)break;
    t.cell[t.length++]=to;owner[to]=id;
   }
   if(t.length<2){owner[start]=-1;continue;}
   t.pace=.20f+.20f*((salt>>8)&255u)/255.f;
   t.rest=.45f+float((salt>>16)&255u)*.005f;
   // A trail can stray back into the light, but never starts there.
   t.offset=(rim?.9f:2*((t.length-1)*.5f/t.pace+t.rest))*float(salt>>24)/255.f;
   if(radius(tile(sample(t,0).p))<=sight)t.offset=0;
   t.kind=strain(radius(tile(sample(t,0).p)),mix(salt^0x87de54a1u));
   trails.push_back(t);
  }
  gone.resize(trails.size());gone.fill(0);
 }
 // New construction attracts walkers along ground paths, not through a ridge.
 // Weapon ranges are independent: towers can also fire over a ridge.
 void survey(const PackedByteArray &sight,const PackedInt32Array &sites,int sense){
  alert.assign(L,0);queue.clear();
  for(int j=0;j<sites.size();j+=5){
   int x=sites[j],y=sites[j+1],w=sites[j+2],h=sites[j+3];
   for(int b=y;b<y+h;b++)for(int a=x;a<x+w;a++){
    alert[b*N+a]=1;queue.push_back(b*N+a);
   }
  }
  for(size_t k=0;k<queue.size();k++){
   int i=queue[k];
   if(alert[i]>sense)continue;
   around(i,[&](int next){
    if(!solid[next]&&!alert[next]){alert[next]=alert[i]+1;queue.push_back(next);}
   });
  }
  for(int j=0;j<sites.size();j+=5){
   if(!sites[j+4])continue;
   float r=sites[j+4]*.1f+.72f;
   Vec c{sites[j]+sites[j+2]*.5f,sites[j+1]+sites[j+3]*.5f};
   for(int y=std::max(0,int(c.y-r));y<=std::min(N-1,int(c.y+r));y++)
    for(int x=std::max(0,int(c.x-r));x<=std::min(N-1,int(c.x+r));x++){
     Vec d=center(y*N+x)-c;
     if(d.dot(d)<=r*r)alert[y*N+x]=1;
    }
  }
  watch.clear();draw.clear();
  for(int id=0;id<int(trails.size());++id){
   if(gone[id])continue;
   bool seen=false,near=false;
   const Trail &t=trails[id];
   for(int j=0;j<t.length;++j){
    int i=ground(t.cell[j]);
    seen|=sight[i]==2;
    near|=alert[i]!=0;
   }
   if(seen)draw.push_back(id);
   if(near)watch.push_back(id);
  }
 }
 PackedFloat32Array view(double clock,bool all)const{
  PackedFloat32Array out;
  int count=int(all?trails.size():draw.size());
  out.resize(count*7);
  auto p=out.ptrw();int n=0;
  for(int k=0;k<count;++k){
   int id=all?k:draw[k];
   if(gone[id])continue;
   Pose a=sample(trails[id],clock);
   p[n++]=a.p.x;p[n++]=a.p.y;p[n++]=float(a.face);
   p[n++]=float(id);p[n++]=a.path;p[n++]=a.walking?1.f:0.f;p[n++]=float(trails[id].kind);
  }
  out.resize(n);return out;
 }
 bool near(const Rect2i &r,double gap,double clock)const{
  if(owner.empty())return false;
  Vec lo{float(r.position.x),float(r.position.y)},hi{lo.x+r.size.x,lo.y+r.size.y};
  for(int y=std::max(0,int((lo.y-gap)*2)-1);y<=std::min(SIDE-1,int((hi.y+gap)*2)+1);y++)
   for(int x=std::max(0,int((lo.x-gap)*2)-1);x<=std::min(SIDE-1,int((hi.x+gap)*2)+1);x++){
    int id=owner[y*SIDE+x];if(id<0||gone[id])continue;
    Vec p=sample(trails[id],clock).p;
    Vec delta{p.x-std::clamp(p.x,lo.x,hi.x),p.y-std::clamp(p.y,lo.y,hi.y)};
    if(delta.dot(delta)<gap*gap)return true;
   }
  return false;
 }
};
