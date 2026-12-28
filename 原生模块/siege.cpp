// Grid combat, fixed 20 Hz. No Godot objects per walker.
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <algorithm>
#include <array>
#include <cmath>
#include <utility>
#include <vector>
using namespace godot;
namespace {
constexpr int N=192, L=N*N;
struct Route {int hit=-1,next=-1;};
struct Cell {
 int dist=-1,owner=0;
 bool hard=false,neck=false,relief=false,edge=false;
 float tip_x=0,tip_y=0;
 float view=0;
 int fresh=0;
 Route best;
 std::vector<Route> ties;
 std::vector<int> crowd;
};
struct Building {int hp=0,armor=0,tower=-1,cool=0,hands=0,catapult=-1,machine=-1,coil=-1,charge=0; bool armed=false; std::vector<int> tiles;};
struct Vec {
 float x=0,y=0;
 Vec operator+(Vec b)const{return {x+b.x,y+b.y};}
 Vec operator-(Vec b)const{return {x-b.x,y-b.y};}
 Vec operator*(float s)const{return {x*s,y*s};}
 float dot(Vec b)const{return x*b.x+y*b.y;}
 float length()const{return std::sqrt(dot(*this));}
 Vec unit()const{return *this*(1.f/std::max(1e-6f,length()));}
};
struct Walker {
 bool local=false;
 int tile=0,hp=100,cool=0,target=0,frame=1;
 int kind=0,claw=10,armor=0;
 Vec p,v,move,side;
 int next_frame=1,hold=0,slip=0,wait=0;
 float checkpoint=0;
 float speed=0,travel=0,bias=0;
 // Queue state: role 1 has right of way at a mouth, role 2 waits for it.
 int role=0,gate=-1,stuck=0,place=0,shift=0,rest=0;
 float key=0;
};
// Upper bound of a move per tick: .068 times the pace. Runners reach .1054,
// witches .1462, everyone else less.
constexpr float top_step(int kind){return kind==3?.15f:.11f;}
uint32_t mix(uint32_t x){
 x^=x>>16;x*=0x7feb352dU;x^=x>>15;x*=0x846ca68bU;return x^(x>>16);
}
Vec center(int i){return {(i%N)+.5f,(i/N)+.5f};}
Vec closest(Vec p,int i){
 Vec d=center(i)-p;
 return {d.x-std::clamp(d.x,-.5f,.5f),d.y-std::clamp(d.y,-.5f,.5f)};
}
int facing(Vec v){
 // 2:1 isometric axes, map to the nearest of the eight rendered headings.
 float x=v.x-v.y,y=(v.x+v.y)*.59f;
 if(std::abs(y)<.414214f*std::abs(x))return x>0?0:4;
 if(std::abs(x)<.414214f*std::abs(y))return y>0?2:6;
 return x>0?(y>0?1:7):(y>0?3:5);
}
template<class F> void around(int i,F visit){
 if(i>=N)visit(i-N);
 if(i%N<N-1)visit(i+1);
 if(i<L-N)visit(i+N);
 if(i%N)visit(i-1);
}
#include "roaming.h"
}
class ValleySiege : public RefCounted {
 GDCLASS(ValleySiege,RefCounted)
 std::vector<Cell> grid;
 std::vector<int> queue,towers;
 std::vector<Walker> mob;
 Outskirts wild;
 std::vector<Building> buildings;
 int alive=0, peak=0, tick=0, isolated=0;
 bool lost=false;
 int durability=100,damage=10,reload=30,shot=25,interval=10,reach=7,limit=3,duration=12;
 int volley=1;
 float R=.17f;
 std::vector<int> order;
 // A mouth is the open cell in front of a one-tile neck. One walker at a
 // time is called in; the others keep a clear ring around its centre.
 struct Mouth {
  int cell=0,neck=0,pass=-1,skip=-1,since=0,feeds=0;
  float best=0;
  std::array<int,4> feed{};
 };
 std::vector<Mouth> mouths;
 static constexpr float QUEUE_RING=.82f;    // waiting distance from the mouth
 static constexpr float QUEUE_ROOM=0.05f;    // slack kept behind a leader
 static constexpr float QUEUE_BACK=0.8f;    // above 1: back off a stalled leader
 static constexpr float CROWDED=16.0f;        // outlook that starts early spacing
 static constexpr int QUEUE_PATIENCE=30;    // ticks before the call is passed on
 // Catapults use their own list, clock and event buffers. Tower events and
 // the array returned by step() keep their original meaning.
 struct Rock {int due=0,source=0;Vec impact;};
 std::vector<int> catapults;
 std::vector<Rock> rocks;
 PackedFloat32Array launches;
 PackedInt32Array impacts;
 float cat_min=4.f,cat_range=13.f,cat_radius=1.6f;
 int cat_flight=32,cat_reload=100,cat_damage=80,cat_edge=40;
 // Industrial defences: active lists only. They share the building clock and
 // report through the array returned by step(), exactly like towers.
 // Ranges are in tiles, reloads in ticks.
 static constexpr float GUN_RANGE=8.5f,GUN_BURST=1.5f,COIL_RANGE=6.f;
 static constexpr int GUN_RELOAD=2,GUN_DAMAGE=32,GUN_TARGETS=3;
 static constexpr int COIL_RELOAD=30,COIL_DAMAGE=84,COIL_TARGETS=10;
 static constexpr float SPIT_RANGE=5.f;
 std::vector<int> machines,coils;
 std::vector<std::pair<float,int>> picks;   // scratch: priority, walker
 PackedFloat32Array spat;
 float fastest=top_step(0);                 // largest top_step in this battle

 // Seed every footprint cell in row-major order. Propagate equal-length
 // alternatives to preserve an existing target after a layout change.
 void rebuild(){
  queue.clear();
  for(int i=0;i<L;i++){
   Cell &c=grid[i];c.dist=-1;c.ties.clear();c.best={};c.neck=c.relief=false;c.fresh=0;
   if(c.owner){c.dist=0;c.best={i,i};queue.push_back(i);}
  }
  for(size_t h=0;h<queue.size();++h){
   int i=queue[h];const Cell &src=grid[i];
   around(i,[&](int j){
    auto &dest=grid[j];
    if(dest.hard || (dest.dist>=0 && dest.dist<=src.dist))return;
    auto push=[&](int hit){
     if(dest.dist<0){
      dest.dist=src.dist+1;dest.best={hit,i};queue.push_back(j);return;
     }
     if(dest.best.hit==hit)return;
     if(hit<dest.best.hit){dest.ties.push_back(dest.best);dest.best={hit,i};return;}
     for(auto &r:dest.ties)if(r.hit==hit)return;
     dest.ties.push_back({hit,i});
    };
    push(src.best.hit);
    for(auto r:src.ties)push(r.hit);
   });
  }
  survey();
  relieve();
 }
 // Avoid a terrain pocket whose exit doubles back around a hard tip.
 // Every feeder must keep an equally short route to every same target.
 void relieve(){
  auto has=[&](int i,int hit){
   if(grid[i].best.hit==hit)return true;
   for(auto r:grid[i].ties)if(r.hit==hit)return true;
   return false;
  };
  auto other=[&](int f,int i,int hit){
   int to=-1;
   around(f,[&](int j){
    if(to<0&&j!=i&&grid[j].dist==grid[i].dist&&!grid[j].relief&&has(j,hit))to=j;
   });
   return to;
  };
  for(int i=0;i<L;i++){
   auto &c=grid[i];int x=i%N,y=i/N;
   if(c.dist<3||c.neck||!c.edge||!x||!y||x==N-1||y==N-1)continue;
   bool w=grid[i-1].hard,e=grid[i+1].hard,n=grid[i-N].hard,s=grid[i+N].hard;
   if(w==e||n==s)continue;
   int hx=e?1:-1,hy=s?N:-N;
   auto around_tip=[&](int out,int side){
    return grid[i+out].dist==c.dist-1&&grid[i+out+side].dist==c.dist-2;
   };
   if(!around_tip(-hy,hx)&&!around_tip(-hx,hy))continue;
   bool safe=true;
   around(i,[&](int f){
    if(grid[f].dist!=c.dist+1)return;
    if(other(f,i,c.best.hit)<0)safe=false;
    for(auto r:c.ties)if(other(f,i,r.hit)<0)safe=false;
   });
   if(!safe)continue;
   c.relief=true;
   around(i,[&](int f){
    auto &d=grid[f];
    if(d.dist!=c.dist+1)return;
    if(d.best.next==i)d.best.next=other(f,i,d.best.hit);
    for(auto &r:d.ties)if(r.next==i)r.next=other(f,i,r.hit);
   });
  }
 }
 // Steering only: keep the centre from drifting into an avoided pocket.
 Vec keep_out(const Walker &z,Vec wanted)const{
  around(z.tile,[&](int j){
   if(!grid[j].relief)return;
   Vec side=center(j)-center(z.tile);
   float cap=std::max(0.f,.48f-(z.p-center(z.tile)).dot(side));
   float into=wanted.dot(side);
   if(into>cap)wanted=wanted-side*(into-cap);
  });
  return wanted;
 }
 int descents(int i)const{
  int count=0;
  around(i,[&](int j){if(grid[j].dist==grid[i].dist-1)++count;});
  return count;
 }
 // Runs only with a path rebuild. A neck has exactly two open sides that
 // are not joined by an open diagonal: a corridor, a doorway or a tight bend.
 void survey(){
  mouths.clear();
  std::vector<int> necks;
  auto open=[&](int x,int y){
   if(x<0||y<0||x>=N||y>=N)return false;
   const auto &c=grid[y*N+x];return !c.hard&&!c.owner;
  };
  for(int i=0;i<L;i++){
   if(grid[i].dist<2)continue;
   int x=i%N,y=i/N;
   bool n=open(x,y-1),e=open(x+1,y),s=open(x,y+1),w=open(x-1,y);
   if(int(n)+int(e)+int(s)+int(w)!=2)continue;
   bool opposite=(n&&s)||(e&&w);
   if(!opposite&&open(x+(e?1:-1),y+(s?1:-1)))continue;
   grid[i].neck=true;necks.push_back(i);
  }
  for(int i:necks)around(i,[&](int a){
   if(grid[a].dist!=grid[i].dist+1||grid[a].neck||descents(a)!=1)return;
   Mouth m;m.cell=a;m.neck=i;
   around(a,[&](int f){
    if(grid[f].dist==grid[a].dist+1&&descents(f)==1)m.feed[m.feeds++]=f;
   });
   mouths.push_back(m);
  });
 }
 // Occupancy of a cell and up to three steps beyond, stalled bodies double.
 float preview(int i,int depth)const{
  const auto &c=grid[i];
  float sum=0;
  for(int n:c.crowd)sum+=mob[n].stuck>4?2.f:1.f;
  if(depth<=0||c.dist<=2)return sum;
  float low=1e9f;
  around(i,[&](int j){
   if(grid[j].dist==c.dist-1&&!grid[j].relief)low=std::min(low,preview(j,depth-1));
  });
  return low<1e9f?sum+.65f*low:sum;
 }
 // Shared by everyone nearby. Cells expire at different ticks.
 float outlook(int i){
  auto &c=grid[i];
  if(c.fresh<=tick){c.view=preview(i,3);c.fresh=tick+6+(i*7)%5;}
  return c.view;
 }
 // Already lined up with the neck: free to walk in.
 bool aligned(const Mouth &m,const Walker &z)const{
  if(z.tile!=m.cell)return false;
  Vec d=z.p-center(m.cell),axis=center(m.neck)-center(m.cell);
  return d.dot(axis)>-.08f&&std::abs(d.x*axis.y-d.y*axis.x)<.3f;
 }
 void direct(){
  for(int k=0;k<int(mouths.size());++k){
   auto &m=mouths[k];Vec c=center(m.cell);
   bool held=false,busy=false;
   int near_id=-1;float score=1e9f;
   auto visit=[&](int cell){
    for(int n:grid[cell].crowd){
     auto &z=mob[n];z.gate=k;
     if(aligned(m,z)){z.role=1;busy=busy||z.stuck>6;continue;}
     z.role=2;
     if(n==m.pass)held=true;
     float s=(z.p-c).length()+(n==m.skip?1.f:0.f);
     if(s<score){score=s;near_id=n;}
    }
   };
   visit(m.cell);
   for(int f=0;f<m.feeds;++f)visit(m.feed[f]);
   if(held){
    float d=(mob[m.pass].p-c).length();
    if(busy||d<m.best-.02f){m.best=std::min(m.best,d);m.since=tick;}
    else if(tick-m.since>QUEUE_PATIENCE){
     // No net progress: call somebody else on the next tick.
     m.skip=m.pass;m.pass=-1;continue;
    }
   }else{
    if(m.pass>=0)m.skip=-1;
    m.pass=-1;
    if(!busy&&near_id>=0){
     m.pass=near_id;m.best=(mob[near_id].p-c).length();m.since=tick;
    }
   }
   if(m.pass>=0)mob[m.pass].role=1;
  }
 }
 Vec guide(int n)const{
  const auto &z=mob[n];const auto &m=mouths[z.gate];
  Vec c=center(m.cell);
  if(z.role==1)return ((aligned(m,z)?center(m.neck):c)-z.p).unit();
  Vec d=z.p-c;float len=d.length();
  Vec out=d.unit();
  Vec want=len<QUEUE_RING?out*std::min(.7f,(QUEUE_RING-len)*4.f)
                         :out*(-std::min(1.f,(len-QUEUE_RING)*3.f));
  if(m.pass>=0&&m.pass!=n){
   // Open the shoulder in front of the walker that has been called.
   const auto &h=mob[m.pass];
   Vec path=(c-h.p).unit(),rel=z.p-h.p;
   float along=rel.dot(path);
   if(rel.length()<2*R+.14f&&along>-.05f){
    Vec side=rel-path*along;
    if(side.length()<.001f)side={-path.y,path.x};
    want=want+side.unit()*.6f-path*.35f;
   }
  }
  return want.length()>1.f?want.unit():want;
 }
 // Only leaders push followers. This breaks the symmetry of an arch and
 // leaves slack in the queue, so a request for room can travel backwards.
 Vec spread(int n,Vec dir)const{
  const auto &z=mob[n];
  const float room=2*R+QUEUE_ROOM;
  Vec push{};float brake=0;
  for(int y=std::max(0,int(z.p.y-room));y<=std::min(N-1,int(z.p.y+room));y++)
   for(int x=std::max(0,int(z.p.x-room));x<=std::min(N-1,int(z.p.x+room));x++)
    for(int j:grid[y*N+x].crowd){
     const auto &o=mob[j];
     if(j==n||o.place>=z.place)continue;
     Vec d=z.p-o.p;float len=d.length();
     if(len>=room||len<.00001f)continue;
     float press=std::min(1.f,(room-len)/QUEUE_ROOM);
     Vec away=d*(1.f/len);
     push=push+away*press;
     float ahead=-away.dot(dir);
     bool stalled=z.role!=2&&o.stuck>6&&ahead>-.2f;
     brake=std::max(brake,press*(stalled?QUEUE_BACK:std::max(0.f,ahead)));
    }
  // Beside terrain, yield sideways and slow down instead of backing off.
  if(!z.role){
   bool edge=false;corner(z.tile,edge);
   if(edge){
    brake=std::min(brake,.7f);
    float back=push.dot(dir);
    if(back<0)push=push-dir*(back*.75f);
   }
  }
  if(push.length()>1.f)push=push.unit();
  Vec out=dir*(1.f-brake)+push*.55f;
  float len=out.length();
  // Dead band: a settled queue stands still.
  if(len<.16f)return {};
  return len>1.f?out*(1.f/len):out;
 }
 // Reserve at a full building: move once to an emptier face of the same
 // building, then stand. Attack slots and reach are unaffected.
 void sidestep(Walker &z,int n,int id){
  if(z.shift<=0){
   const auto &c=grid[z.tile];
   if(tick<z.rest||(tick+n)%10||c.crowd.size()<3)return;
   int best=-1;size_t least=c.crowd.size()-1;
   around(z.tile,[&](int j){
    const auto &d=grid[j];
    if(d.dist!=1||d.crowd.size()>=least)return;
    Route r=choose(j,id);
    if(r.hit<0||grid[r.hit].owner!=id)return;
    least=d.crowd.size();best=j;
   });
   if(best<0)return;
   z.side=center(best)-center(z.tile);
   z.shift=20;z.rest=tick+120;
  }
  --z.shift;
  z.move=avoid(n,z.v*.54f+z.side*(.32f*z.speed));
 }
 Route choose(int tile,int current)const{
  const auto &c=grid[tile];
  if(current<=0||c.best.hit<0||grid[c.best.hit].owner==current)return c.best;
  for(auto r:c.ties)if(grid[r.hit].owner==current)return r;
  return c.best;
 }
 // The initial positions stay in the spatial buckets until every disc has
 // chosen its displacement. Process the front first so the rear can follow.
 // Each contact yields a half-plane in relative velocity space. Preserving
 // the initial separation along its normal also protects interpolated frames.
 struct Plane {Vec n;float bound;};
 static Vec clip(Vec wanted,const Plane *planes,int count){
  Vec v=wanted;
  for(int i=0;i<count;i++){
   const auto &a=planes[i];
   if(a.n.dot(v)<=a.bound)continue;
   Vec base=a.n*a.bound,tangent={-a.n.y,a.n.x};
   float lo=-1.f,hi=1.f;
   for(int j=0;j<i;j++){
    float t=planes[j].n.dot(tangent);
    float gap=planes[j].bound-planes[j].n.dot(base);
    if(t>1e-6f)hi=std::min(hi,gap/t);
    else if(t< -1e-6f)lo=std::max(lo,gap/t);
    else if(gap<0)return {};
   }
   if(lo>hi)return {};
   v=base+tangent*std::clamp(wanted.dot(tangent),lo,hi);
  }
  return v;
 }
 Vec avoid(int n,Vec wanted)const{
  auto &z=mob[n];Vec p=z.p;
  Plane planes[64];int count=0;
  // Upper bounds of this walker's move and of its neighbour's. Without a
  // witch in the pair both are .11, which is the original contact range.
  const float step=top_step(z.kind);
  auto constrain=[&](Vec d,float gap,Vec other,float theirs=.11f){
   const float room=gap+(step+theirs);
   if(d.dot(d)>room*room)return;
   float len=d.length();
   if(len<.00001f)return;
   Vec normal=d*(1.f/len);
   float available=std::max(0.f,len-gap+normal.dot(other)-.0015f);
   if(available<step && count<64)planes[count++]={normal,available};
  };
  if(p.x<R+step)constrain({-p.x,0},R,{});
  if(N-p.x<R+step)constrain({N-p.x,0},R,{});
  if(p.y<R+step)constrain({0,-p.y},R,{});
  if(N-p.y<R+step)constrain({0,N-p.y},R,{});
  float span=2*R+(step+fastest);
  for(int y=std::max(0,int(p.y-span));y<=std::min(N-1,int(p.y+span));y++)
   for(int x=std::max(0,int(p.x-span));x<=std::min(N-1,int(p.x+span));x++){
    int i=y*N+x;auto &c=grid[i];
    if(c.hard||c.owner)constrain(closest(p,i),R,{});
    for(int j:c.crowd)if(n!=j&&mob[j].hp>0)
     constrain(mob[j].p-p,2*R,mob[j].move,top_step(mob[j].kind));
   }
  // Positions near 100 have a coarse float grid. Check the displacement that
  // is really stored: q-p is exact here, so p+move lands on q again.
  Vec v=clip(wanted,planes,count),q=p+v;
  auto fits=[&](Vec m){
   for(int i=0;i<count;i++)if(planes[i].n.dot(m)>planes[i].bound)return false;
   return true;
  };
  Vec stored=q-p;
  if(fits(stored))return stored;
  // Rounded across a contact: take the closest legal grid point, so sliding
  // continues. Standing still is always legal, as every bound is >= 0.
  auto nudge=[](float a,int k){
   for(;k>0;--k)a=std::nextafter(a,1e9f);
   for(;k<0;++k)a=std::nextafter(a,-1e9f);
   return a;
  };
  Vec best{};float least=1e9f;
  for(int y=-2;y<=2;y++)for(int x=-2;x<=2;x++){
   Vec m=Vec{nudge(q.x,x),nudge(q.y,y)}-p,e=m-v;
   float error=e.dot(e);
   if(error<least&&fits(m)){least=error;best=m;}
  }
  return best;
 }
 // Offset away from convex terrain tips; edge reports any hard neighbour.
 Vec corner(int i,bool &edge)const{
  const auto &c=grid[i];edge=edge||c.edge;
  return {c.tip_x,c.tip_y};
 }
 Vec scan_corner(int i,bool &edge)const{
  Vec out{};int x=i%N,y=i/N;
  auto solid=[&](int a,int b){
   return a>=0&&b>=0&&a<N&&b<N&&grid[b*N+a].hard;
  };
  for(int dy=-1;dy<=1;dy++)for(int dx=-1;dx<=1;dx++){
   if((!dx&&!dy)||!solid(x+dx,y+dy))continue;
   edge=true;
   if(dx&&dy&&!solid(x+dx,y)&&!solid(x,y+dy))
    out=out-Vec{float(dx),float(dy)};
  }
  return out;
 }
 // A straight shortcut must stay on reachable cells and never climb.
 bool clear_way(Vec from,Vec to,int top)const{
  Vec d=to-from;int steps=std::max(1,int(std::ceil(d.length()/.3f)));
  const float m=R*.9f;
  for(int k=1;k<=steps;k++){
   Vec q=from+d*(float(k)/steps);
   if(q.x<m||q.y<m||q.x>=N-m||q.y>=N-m)return false;
   const auto &c=grid[int(q.y)*N+int(q.x)];
   if(c.dist<=0||c.dist>top)return false;
   for(int s=0;s<4;s++){
    const auto &w=grid[int(q.y+(s&2?m:-m))*N+int(q.x+(s&1?m:-m))];
    if(w.hard||w.owner)return false;
   }
  }
  return true;
 }
 // Look up to four cells down the route and round the bend early. Keeping
 // the lateral offset lets neighbours turn in parallel lanes.
 Vec bend(const Walker &z,int id,Vec dir,bool &edge)const{
  Vec rel=z.p-center(z.tile),aim{};
  Vec points[4];int count=0,t=z.tile;
  corner(t,edge);
  for(int k=0;k<4;k++){
   if(grid[t].neck||grid[t].dist<=2)break;
   Route r=choose(t,id);
   if(r.hit<0||r.next<0||grid[r.hit].owner!=id)break;
   t=r.next;
   Vec tip=corner(t,edge);
   points[count++]=grid[t].neck?center(t):center(t)+rel*.6f+tip*.14f;
  }
  if(!edge)return dir;
  for(int k=count-1;k>0;k--)
   if(clear_way(z.p,points[k],grid[z.tile].dist)){aim=points[k]-z.p;break;}
  if(aim.length()<.1f)return dir;
  Vec out=dir+aim.unit()*1.5f;
  return out.length()<.1f?dir:out.unit();
 }
 Vec steer(const Walker &z,Route r,int id){
  // Hold the centre line in a neck, without the lateral drift used outside.
  if(grid[z.tile].neck)return (center(r.next)-z.p).unit();
  // Follow descending neighbours. Prefer the open side when two routes to
  // the same nearest target tie. No change of target due to congestion.
  Vec pref{},rel=z.p-center(z.tile);int count=0;
  auto &c=grid[z.tile];
  around(z.tile,[&](int j){
   if(grid[j].dist!=c.dist-1||grid[j].relief)return;
   if(j!=r.next){
    auto other=choose(j,id);
    if(other.hit<0||grid[other.hit].owner!=id)return;
   }
   Vec dir=center(j)-center(z.tile);
   Vec side={-dir.y,dir.x};
   int near_side=z.tile+(side.y>0?N:side.y<0?-N:side.x>0?1:-1);
   float offset=rel.dot(side);
   float slide=0;
   // Give blocked shoulders room near a concave terrain corner.
   int flank=j+(offset>0?1:-1)*(near_side-z.tile);
   if(flank>=0&&flank<L&&(grid[flank].hard||grid[flank].owner))
    slide-=std::clamp(offset,-.4f,.4f)*1.4f;
   float weight=(.85f+std::abs((center(r.hit)-z.p).dot(dir))*.14f)
               /(1.f+.16f*outlook(j));
   pref=pref+(dir+side*slide)*weight;count++;
  });
  if(!count||pref.length()<.04f)return center(r.next)-center(z.tile);
  bool edge=false;
  Vec dir=bend(z,id,pref.unit(),edge);
  // Moving bands of pressure, with individual left/right tendencies.
  float a=z.p.x*.83f+z.p.y*.32f+tick*.029f;
  float b=z.p.y*.72f-z.p.x*.49f-tick*.041f;
  float shift=(.46f*std::sin(a)+.31f*std::sin(b)+z.bias*.29f)*(c.dist<=2?.32f:1.f)*(edge?.35f:1.f);
  Vec attempt=(dir+Vec{-dir.y,dir.x}*shift).unit();
  Vec ahead=z.p+attempt*z.speed;
  int x=std::clamp(int(ahead.x),0,N-1),y=std::clamp(int(ahead.y),0,N-1);
  return grid[y*N+x].dist>c.dist?dir:attempt;
 }
 void divert(Walker &z,int n,Vec forward){
  if(z.wait>0)--z.wait;
  if((tick+n)%10!=0)return;
  float delta=z.travel-z.checkpoint;
  z.checkpoint=z.travel;
  auto &c=grid[z.tile];
  if(delta>.14f||z.wait||c.dist<=1||(c.crowd.size()<3&&outlook(z.tile)<6.f))return;
  float best=0;
  int exits=0;
  around(z.tile,[&](int j){
   auto &dest=grid[j];if(dest.dist<=0)return;
   ++exits;
   if(dest.relief)return;
   if(dest.dist>c.dist+1||dest.crowd.size()>=c.crowd.size())return;
   Vec side=center(j)-center(z.tile);
   float cross=forward.x*side.y-forward.y*side.x;
   if(std::abs(cross)<.36f)return;
   float score=float(c.crowd.size()-dest.crowd.size())+z.bias*cross*.43f+forward.dot(side)
               +.35f*(outlook(z.tile)-outlook(j));
   if(score>best){best=score;z.side=side;}
  });
  if(exits>=3&&best>0){
   z.slip=12+(mix(n+tick)%12);
   z.wait=z.slip+19+(mix(n+tick+7)%20);
  }
 }
 void remove_from_cell(int n){
  auto &list=grid[mob[n].tile].crowd;
  auto it=std::find(list.begin(),list.end(),n);
  if(it!=list.end()){*it=list.back();list.pop_back();}
 }
 void shoot(int id,PackedInt32Array &events){
  auto &b=buildings[id];
  if(!b.hp||b.cool>0){if(b.cool>0)--b.cool;return;}
  int p=b.tower,x=p%N,y=p/N,best=-1;
  float score=1e9f;
  for(int v=std::max(0,y-reach);v<=std::min(N-1,y+reach);v++)
   for(int u=std::max(0,x-reach);u<=std::min(N-1,x+reach);u++)
    for(int n:grid[v*N+u].crowd){
     auto &z=mob[n];Vec diff=z.p-center(p);float r=diff.dot(diff);
     if(r>reach*reach)continue;
     float s=grid[z.tile].dist*64+r;
     if(s<score){best=n;score=s;}
    }
  if(best<0)return;
  b.cool=interval-1;
  auto hit=[&](int n){
   auto &z=mob[n];int remaining=wound(z,shot,false);
   events.push_back(-id);events.push_back(n);events.push_back(remaining);
   if(z.hp<=0){remove_from_cell(n);--alive;}
  };
  Vec aim=mob[best].p;
  hit(best);
  // A short fan of bolts, capped by the tower's volley count. Every bolt
  // must have its own live target within both the fan and the tower radius.
  int left=volley-1;
  if(!left)return;
  for(int v=std::max(0,int(aim.y)-1);v<=std::min(N-1,int(aim.y)+1);v++)
   for(int u=std::max(0,int(aim.x)-1);u<=std::min(N-1,int(aim.x)+1);u++){
    auto &ids=grid[v*N+u].crowd;
    for(int k=int(ids.size())-1;k>=0;k--){
     int n=ids[k];
     if(n==best)continue;
     Vec d=mob[n].p-aim,r=mob[n].p-center(p);
     if(d.dot(d)>.96f||r.dot(r)>reach*reach)continue;
     hit(n);if(!--left)return;
    }
   }
 }
 // Armour takes the whole hit that meets it: damage beyond the last plate is
 // lost, never passed on to health. Bolts and bullets chip a fifth, rounded
 // up; heavy hits (catapult, Tesla) count double against armour.
 // Returns armour plus health, the value used in events and snapshots.
 static int wound(Walker &z,int amount,bool heavy){
  if(z.armor>0)z.armor=std::max(0,z.armor-(heavy?amount*2:(amount+4)/5));
  else z.hp-=amount;
  return z.hp+z.armor;
 }
 // Building armour is stored in fifths of a point, so small hits never round.
 // A hit wears off four fifths of its damage; whatever the last plate cannot
 // stop goes on to health. Piercing hits leave the armour untouched.
 static constexpr int ARMOR_UNIT=5,ARMOR_WEAR=4;
 static void batter(Building &b,int amount,bool pierce){
  if(!pierce&&b.armor>0){
   int wear=std::min(b.armor,amount*ARMOR_WEAR);
   b.armor-=wear;amount-=(wear+ARMOR_WEAR-1)/ARMOR_WEAR;
  }
  b.hp=std::max(0,b.hp-amount);
  if(!b.hp)b.armor=0;
 }
 // Whole points as seen by GDScript, rounded up while any armour is left.
 static int plates(const Building &b){return (b.armor+ARMOR_UNIT-1)/ARMOR_UNIT;}
 // Visit living walkers inside a circle, reading only the buckets it covers.
 // The visitor gets the squared distance and must not change the buckets.
 template<class F> void within(Vec o,float range,F visit)const{
  const int left=std::max(0,int(o.x-range)),right=std::min(N-1,int(o.x+range));
  const int top=std::max(0,int(o.y-range)),bottom=std::min(N-1,int(o.y+range));
  for(int y=top;y<=bottom;y++)
   for(int x=left;x<=right;x++)
    for(int n:grid[y*N+x].crowd){
     Vec d=mob[n].p-o;float r=d.dot(d);
     if(r<=range*range)visit(n,r);
    }
 }
 // Advance the clock of an active building. True when it may fire now.
 bool ready(int id){
  if(id>=int(buildings.size()))return false;
  auto &b=buildings[id];
  if(b.hp<=0)return false;
  if(b.cool>0){--b.cool;return false;}
  return alive>0;
 }
 // Hit the first entries of picks in priority order, ties by walker index.
 // A walker sits in one bucket, so it is picked once and can die only once.
 void hit_picks(int id,int most,int amount,bool heavy,PackedInt32Array &events){
  most=std::min(most,int(picks.size()));
  std::partial_sort(picks.begin(),picks.begin()+most,picks.end());
  for(int k=0;k<most;k++){
   int n=picks[k].second;auto &z=mob[n];
   int remaining=wound(z,amount,heavy);
   events.push_back(-id);events.push_back(n);events.push_back(remaining);
   if(z.hp<=0){remove_from_cell(n);--alive;}
  }
 }
 // Machine gun: the walker nearest to the gun, then its closest neighbours
 // inside the burst circle that are also within range of the gun.
 void strafe(int id,PackedInt32Array &events){
  if(!ready(id))return;
  auto &b=buildings[id];b.cool=GUN_RELOAD-1;
  Vec origin{b.machine%N+1.f,b.machine/N+1.f};
  int best=-1;float least=1e9f;
  within(origin,GUN_RANGE,[&](int n,float r){
   if(r<least||(r==least&&n<best)){least=r;best=n;}
  });
  if(best<0)return;
  picks.clear();
  within(mob[best].p,GUN_BURST,[&](int n,float r){
   Vec d=mob[n].p-origin;
   if(n==best)r=-1.f;
   else if(d.dot(d)>GUN_RANGE*GUN_RANGE)return;
   picks.emplace_back(r,n);
  });
  hit_picks(id,GUN_TARGETS,GUN_DAMAGE,false,events);
 }
 // Tesla coil: stores one unit per tick while it runs, target or not, and
 // holds a single full shot. A full coil fires as soon as a walker is in
 // range, then starts again from zero. Armoured walkers are hit first, then
 // the nearest.
 void discharge(int id,PackedInt32Array &events){
  if(id>=int(buildings.size()))return;
  auto &b=buildings[id];
  if(b.hp<=0){b.charge=0;return;}
  if(b.charge<COIL_RELOAD)++b.charge;
  if(b.charge<COIL_RELOAD||alive<=0)return;
  Vec origin{b.coil%N+1.f,b.coil/N+1.f};
  picks.clear();
  within(origin,COIL_RANGE,[&](int n,float r){
   picks.emplace_back(mob[n].armor>0?r-1000.f:r,n);
  });
  if(picks.empty())return;
  b.charge=0;
  hit_picks(id,COIL_TARGETS,COIL_DAMAGE,true,events);
 }
 // Range and supercover line of sight to the centre of a footprint tile.
 // Cells count as closed squares, so a line that only touches a corner of
 // solid terrain or of another building is blocked as well.
 bool sees(Vec p,int hit,int id)const{
  Vec to=center(hit),d=to-p;
  if(d.dot(d)>SPIT_RANGE*SPIT_RANGE)return false;
  constexpr float slack=.001f;
  const int left=std::max(0,int(std::min(p.x,to.x)-slack));
  const int right=std::min(N-1,int(std::max(p.x,to.x)+slack));
  const int top=std::max(0,int(std::min(p.y,to.y)-slack));
  const int bottom=std::min(N-1,int(std::max(p.y,to.y)+slack));
  const float half=.5f*(std::abs(d.x)+std::abs(d.y))+slack;
  for(int y=top;y<=bottom;y++)
   for(int x=left;x<=right;x++){
    const auto &c=grid[y*N+x];
    if(c.owner?c.owner==id:!c.hard)continue;
    Vec m=center(y*N+x)-p;
    if(std::abs(d.x*m.y-d.y*m.x)<=half)return false;
   }
  return true;
 }
 // A standing spitter is an obstacle. It must not settle in or beside a
 // one-tile neck, in the queue of a mouth or in the attack row, where it
 // would lock out the horde. There it keeps walking and spits on the move.
 bool may_settle(const Walker &z)const{
  const auto &c=grid[z.tile];
  bool room=!c.neck&&!z.role&&c.dist>1;
  around(z.tile,[&](int j){room=room&&!grid[j].neck;});
  return room;
 }
 // Walk the flow field for the distance covered during the flight, so the
 // lead bends around walls and stops in front of the attacked building.
 Vec forecast(Vec p,int tile,int target,float speed)const{
  float left=speed*cat_flight;
  while(left>0&&grid[tile].dist>1){
   int next=choose(tile,target).next;
   Vec d=center(next)-p;float len=d.length();
   if(len>=left)return p+d*(left/len);
   p=center(next);left-=len;tile=next;
  }
  return p;
 }
 // Damage is resolved only on arrival, against the positions at that tick.
 void land_rocks(){
  size_t keep=0;
  for(size_t k=0;k<rocks.size();++k){
   Rock s=rocks[k];
   if(s.due>tick){rocks[keep++]=s;continue;}
   Vec a=s.impact;
   for(int y=std::max(0,int(a.y-cat_radius));y<=std::min(N-1,int(a.y+cat_radius));y++)
    for(int x=std::max(0,int(a.x-cat_radius));x<=std::min(N-1,int(a.x+cat_radius));x++){
     auto &ids=grid[y*N+x].crowd;
     // Removal swaps in the last entry, which was already visited.
     for(int j=int(ids.size())-1;j>=0;j--){
      int n=ids[j];auto &z=mob[n];
      float r=(z.p-a).length();
      if(r>cat_radius)continue;
      int remaining=wound(z,cat_edge+int(std::lround((cat_damage-cat_edge)*(1.f-r/cat_radius))),true);
      impacts.push_back(-s.source);impacts.push_back(n);impacts.push_back(remaining);
      if(z.hp<=0){remove_from_cell(n);--alive;}
     }
    }
  }
  rocks.resize(keep);
 }
 // Scan local buckets only when loaded. An idle catapult looks every 5 ticks.
 void launch(int id){
  if(id>=int(buildings.size()))return;
  auto &b=buildings[id];
  if(b.hp<=0||b.catapult<0)return;
  if(b.cool>0){--b.cool;return;}
  int ax=b.catapult%N,ay=b.catapult/N,span=int(std::ceil(cat_range))+2;
  Vec origin{ax+1.f,ay+1.f},impact{};
  float best=-1e9f;bool found=false;
  for(int y=std::max(0,ay+1-span);y<=std::min(N-1,ay+span);y++)
   for(int x=std::max(0,ax+1-span);x<=std::min(N-1,ax+span);x++){
    int tile=y*N+x;const auto &ids=grid[tile].crowd;
    if(ids.empty())continue;
    Vec mean{};float speed=0;
    for(int n:ids){mean=mean+mob[n].p;speed+=mob[n].v.length();}
    float share=1.f/ids.size();
    Vec aim=forecast(mean*share,tile,mob[ids.front()].target,speed*share);
    float r=(aim-origin).length();
    if(r<cat_min||r>cat_range)continue;
    float score=0;
    for(int v=std::max(0,y-1);v<=std::min(N-1,y+1);v++)
     for(int u=std::max(0,x-1);u<=std::min(N-1,x+1);u++)
      score+=float(grid[v*N+u].crowd.size());
    // Spread several catapults over different clusters.
    for(const auto &s:rocks)if((s.impact-aim).length()<cat_radius)score*=.5f;
    // Prefer the group closest to a building when density ties.
    score-=std::min(grid[tile].dist,200)*.001f;
    if(score>best){best=score;impact=aim;found=true;}
   }
  if(!found){b.cool=4;return;}
  b.cool=cat_reload-1;
  Rock s;s.due=tick+cat_flight;s.source=id;s.impact=impact;
  rocks.push_back(s);
  launches.push_back(float(id));
  launches.push_back(origin.x);launches.push_back(origin.y);
  launches.push_back(impact.x);launches.push_back(impact.y);
 }
protected:
 static void _bind_methods(){
  ClassDB::bind_method(D_METHOD("wild_seed","terrain","fronts","seed","sight"),&ValleySiege::wild_seed);
  ClassDB::bind_method(D_METHOD("wild_survey","sight","sites","sense"),&ValleySiege::wild_survey);
  ClassDB::bind_method(D_METHOD("wild_near","footprint","gap","time"),&ValleySiege::wild_near);
  ClassDB::bind_method(D_METHOD("wild_view","time","all"),&ValleySiege::wild_view);
  ClassDB::bind_method(D_METHOD("wild_flags"),&ValleySiege::wild_flags);
  ClassDB::bind_method(D_METHOD("wild_restore","flags"),&ValleySiege::wild_restore);
  ClassDB::bind_method(D_METHOD("wild_alarm","time"),&ValleySiege::wild_alarm);
  ClassDB::bind_method(D_METHOD("wild_join","time","marching"),&ValleySiege::wild_join);
  ClassDB::bind_method(D_METHOD("tune","stats"),&ValleySiege::tune);
  ClassDB::bind_method(D_METHOD("configure","land","occupied","health","tower_indices"),&ValleySiege::configure);
  ClassDB::bind_method(D_METHOD("sync_layout","occupied","health","tower_indices"),&ValleySiege::sync_layout);
  ClassDB::bind_method(D_METHOD("occupied_by_unit","tile"),&ValleySiege::occupied_by_unit);
  ClassDB::bind_method(D_METHOD("unit_near","area","clearance"),&ValleySiege::unit_near);
  ClassDB::bind_method(D_METHOD("spawn","tiles"),&ValleySiege::spawn);
  ClassDB::bind_method(D_METHOD("spawn_wave","cells","kinds"),&ValleySiege::spawn_wave);
  ClassDB::bind_method(D_METHOD("spawn_infected","tile"),&ValleySiege::spawn_infected);
  ClassDB::bind_method(D_METHOD("isolated_count"),&ValleySiege::isolated_count);
  ClassDB::bind_method(D_METHOD("kinds"),&ValleySiege::kinds);
  ClassDB::bind_method(D_METHOD("sync_towers","tower_indices"),&ValleySiege::sync_towers);
  ClassDB::bind_method(D_METHOD("nearest","tile","current"),&ValleySiege::nearest);
  ClassDB::bind_method(D_METHOD("step"),&ValleySiege::step);
  ClassDB::bind_method(D_METHOD("tune_catapult","stats"),&ValleySiege::tune_catapult);
  ClassDB::bind_method(D_METHOD("sync_catapults","anchors"),&ValleySiege::sync_catapults);
  ClassDB::bind_method(D_METHOD("sync_industrial","machine_indices","tesla_indices"),&ValleySiege::sync_industrial);
  ClassDB::bind_method(D_METHOD("coil_charge","id"),&ValleySiege::coil_charge);
  ClassDB::bind_method(D_METHOD("load_coils","stored"),&ValleySiege::load_coils);
  ClassDB::bind_method(D_METHOD("sync_armor","points"),&ValleySiege::sync_armor);
  ClassDB::bind_method(D_METHOD("building_armor","id"),&ValleySiege::building_armor);
  BIND_CONSTANT(GUN_RELOAD);
  BIND_CONSTANT(COIL_RELOAD);
  ClassDB::bind_method(D_METHOD("spits"),&ValleySiege::spits);
  ClassDB::bind_method(D_METHOD("rock_launches"),&ValleySiege::rock_launches);
  ClassDB::bind_method(D_METHOD("rock_hits"),&ValleySiege::rock_hits);
  ClassDB::bind_method(D_METHOD("snapshot"),&ValleySiege::snapshot);
  ClassDB::bind_method(D_METHOD("live_count"),&ValleySiege::live_count);
  ClassDB::bind_method(D_METHOD("max_attackers"),&ValleySiege::max_attackers);
 }
public:
 // GDScript owns game balance. Transfer it once per wave.
 void tune(const PackedInt32Array &s){
  ERR_FAIL_COND(s.size()!=10);
  for(int i=0;i<10;++i)ERR_FAIL_COND(s[i]<=0);
  durability=s[0];damage=s[1];reload=s[2];shot=s[3];interval=s[4];
  reach=std::min(N,s[5]);limit=s[6];duration=s[7];R=std::min(25,s[8])/100.f;volley=s[9];
 }
 void configure(const PackedByteArray &land,const PackedInt32Array &occ,const PackedInt32Array &hp,const PackedInt32Array &turrets){
  ERR_FAIL_COND(land.size()!=L||occ.size()!=L||hp.size()<2||hp.size()!=turrets.size());
  grid.clear();grid.resize(L);mob.clear();alive=peak=tick=isolated=0;lost=false;
  buildings.clear();order.clear();
  catapults.clear();rocks.clear();launches.clear();impacts.clear();
  machines.clear();coils.clear();spat.clear();fastest=top_step(0);
  for(int i=0;i<L;i++)grid[i].hard=land[i]>=2;
  for(int i=0;i<L;i++){
   bool edge=false;Vec tip=scan_corner(i,edge);
   grid[i].edge=edge;grid[i].tip_x=tip.x;grid[i].tip_y=tip.y;
  }
  sync_layout(occ,hp,turrets);
 }
 bool occupied_by_unit(int tile)const{
  if(tile<0||tile>=int(grid.size()))return false;
  int x=tile%N,y=tile/N;
  for(int v=std::max(y-1,0);v<=std::min(N-1,y+1);v++)
   for(int u=std::max(0,x-1);u<=std::min(N-1,x+1);u++)
    for(int n:grid[v*N+u].crowd){
     Vec d=closest(mob[n].p,tile);
     if(d.dot(d)<R*R)return true;
    }
  return false;
 }
 // True when a living disc's edge is closer than clearance to the footprint.
 // A footprint is a solid rectangle, so one query covers all of its tiles.
 bool unit_near(const Rect2i &area,double clearance)const{
  if(grid.empty()||!alive||clearance<=0||area.size.x<=0||area.size.y<=0)return false;
  const float x0=float(area.position.x),y0=float(area.position.y);
  const float x1=x0+float(area.size.x),y1=y0+float(area.size.y);
  const float span=float(clearance)+R;
  const int left=std::max(0,int(std::floor(x0-span)));
  const int right=std::min(N-1,int(std::floor(x1+span)));
  const int top=std::max(0,int(std::floor(y0-span)));
  const int bottom=std::min(N-1,int(std::floor(y1+span)));
  for(int v=top;v<=bottom;v++)
   for(int u=left;u<=right;u++)
    for(int n:grid[v*N+u].crowd){
     const auto &z=mob[n];
     if(z.hp<=0)continue;
     Vec d{z.p.x-std::clamp(z.p.x,x0,x1),z.p.y-std::clamp(z.p.y,y0,y1)};
     if(d.dot(d)<span*span)return true;
    }
  return false;
 }
 void sync_layout(const PackedInt32Array &occ,const PackedInt32Array &hp,const PackedInt32Array &turrets){
  ERR_FAIL_COND(grid.size()!=L||occ.size()!=L||hp.size()<2||hp.size()!=turrets.size());
  // IDs never get recycled. Resize in place to keep the reload clock.
  buildings.resize(hp.size());
  for(int i=1;i<hp.size();i++){
   buildings[i].tiles.clear();buildings[i].hp=hp[i];
  }
  sync_towers(turrets);
  for(int i=0;i<L;i++){
   grid[i].owner=0;
   int id=occ[i]; if(id>0&&id<hp.size()&&hp[id]>0){
    buildings[id].tiles.push_back(i);grid[i].owner=id;
   }
  }
  rebuild();
 }
 // Staffing changes only the active list. Reload clocks pause and resume,
 // and the path field needs no rebuild.
 void sync_towers(const PackedInt32Array &turrets){
  ERR_FAIL_COND(turrets.size()!=int64_t(buildings.size()));
  towers.clear();
  for(int i=1;i<turrets.size();i++){
   int at=turrets[i];bool on=at>=0&&at<L;
   buildings[i].tower=on?at:-1;
   if(on)towers.push_back(i);
  }
 }
 // Kinds: 0 walker, 1 runner, 2 brute, 3 witch, 4 spitter, 5 ironclad.
 // All share one disc radius.
 // Only infections may appear on open ground that has no route (cut_off).
 bool add_walker(int i,int kind,bool cut_off=false,const Outskirts::Pose *patrol=nullptr){
  if(i<0||i>=L||kind<0||kind>5||grid[i].dist==0)return false;
  if(grid[i].dist<0&&(!cut_off||grid[i].hard))return false;
  auto &list=grid[i].crowd;
  if(!patrol&&list.size()>=4)return false;
  constexpr float pace[6]={1.f,1.55f,.65f,2.15f,.55f,.47f};
  constexpr int health[6]={0,70,600,120,145,240};
  constexpr int claws[6]={0,8,28,20,18,24};
  Walker z;z.tile=i;z.kind=kind;
  // Walkers follow tune(); every other kind has fixed health and claws.
  z.hp=kind?health[kind]:durability;
  z.armor=kind==5?160:0;
  z.claw=kind?claws[kind]:damage;
  uint32_t key=mix(i*11U+uint32_t(mob.size())*337U);
  float j=std::min(.062f,.25f-R);
  int x=i%N,y=i/N;
  for(int k=0;k<4;k++){
   int slot=(k+(key&3))%4;
   z.p=center(i)+Vec{((slot&1)?.25f:-.25f)+j*(int((key>>4)&255)-127)/128,
                     ((slot&2)?.25f:-.25f)+j*(int((key>>12)&255)-127)/128};
   if(patrol){z.p=patrol->p;z.travel=patrol->path;z.local=true;}
   // Walkers already on the move can reach in from neighbouring cells.
   bool open=true;
   for(int v=std::max(0,y-1);open&&v<=std::min(N-1,y+1);v++)
    for(int u=std::max(0,x-1);open&&u<=std::min(N-1,x+1);u++)
     for(int n:grid[v*N+u].crowd)if((mob[n].p-z.p).length()<2*R){open=false;break;}
   if(!open)continue;
   z.speed=std::min(.068f,(.82f+((key>>20)&255)*.00199f)*.5f/duration)*pace[kind];
   z.bias=(int((mix(key)>>12)&255)-127)/128.f;
   if(grid[i].dist>0)z.frame=facing(center(grid[i].best.next)-z.p);
   list.push_back(int(mob.size()));mob.push_back(z);alive++;
   fastest=std::max(fastest,top_step(kind));
   return true;
  }
  return false;
 }
 void wild_seed(const PackedByteArray &terrain,const PackedInt32Array &fronts,int seed,int sight){
  ERR_FAIL_COND(terrain.size()!=L||fronts.size()%4||sight<1);
  wild.seed(terrain,fronts,mix(uint32_t(seed)),sight);
 }
 void wild_survey(const PackedByteArray &sight,const PackedInt32Array &sites,int sense){
  ERR_FAIL_COND(sight.size()!=L||sites.size()%5||sense<0||sense>=N);
  for(int i=0;i<sites.size();i+=5){
   ERR_FAIL_COND(sites[i]<0||sites[i+1]<0||sites[i+2]<1||sites[i+3]<1||
                 sites[i]>N-sites[i+2]||sites[i+1]>N-sites[i+3]||sites[i+4]<0||sites[i+4]>10*N);
  }
  wild.survey(sight,sites,sense);
 }
 bool wild_near(const Rect2i &area,double clearance,double clock)const{
  return wild.near(area,clearance+R,clock);
 }
 PackedFloat32Array wild_view(double clock,bool all)const{return wild.view(clock,all);}
 PackedByteArray wild_flags()const{return wild.gone;}
 bool wild_restore(const PackedByteArray &flags){
  if(flags.size()!=wild.gone.size())return false;
  for(auto b:flags)if(b>1)return false;
  wild.gone=flags;
  return true;
 }
 bool wild_alarm(double clock)const{
  for(int id:wild.watch)if(!wild.gone[id]&&wild.alert[Outskirts::tile(Outskirts::sample(wild.trails[id],clock).p)])return true;
  return false;
 }
 // Transfer only the disturbed walkers. Existing walker indices, including
 // the airborne rock targets, remain valid. No path search for idle groups.
 PackedInt32Array wild_join(double clock,bool marching){
  PackedInt32Array joined;
  if(lost||grid.empty()||wild.trails.empty())return joined;
  int from=int(mob.size());
  auto wake=[&](int id,Outskirts::Pose pose){
   if(add_walker(Outskirts::tile(pose.p),wild.trails[id].kind,false,&pose)){
    wild.gone.set(id,1);joined.push_back(id);
   }
  };
  for(int id:wild.watch){
   if(wild.gone[id])continue;
   auto pose=Outskirts::sample(wild.trails[id],clock);
   if(wild.alert[Outskirts::tile(pose.p)])wake(id,pose);
  }
  // Four ticks before the next proximity check. A passing wave rouses
  // nearby locals. Recruits only engage their immediate collision neighbours,
  // otherwise a stationary group would set off the whole map in a chain.
  if(marching)for(int n=0;n<from;++n){
   const auto &z=mob[n];
   if(z.hp<=0)continue;
   Vec p=z.p;
   float trigger=!z.local||z.kind==3?1.04f:z.kind==1?.88f:.65f;
   constexpr int side=Outskirts::SIDE;
   for(int y=std::max(0,int(2*(p.y-trigger)));y<=std::min(side-1,int(2*(p.y+trigger)));++y)
    for(int x=std::max(0,int(2*(p.x-trigger)));x<=std::min(side-1,int(2*(p.x+trigger)));++x){
     int id=wild.owner[y*side+x];
     if(id<0||wild.gone[id])continue;
     auto pose=Outskirts::sample(wild.trails[id],clock);
     Vec d=p-pose.p;
     if(d.dot(d)<trigger*trigger)wake(id,pose);
    }
  }
  return joined;
 }
 int spawn(const PackedInt32Array &tiles){
  int total=0;
  if(grid.empty()||lost)return 0;
  for(int i:tiles)if(add_walker(i,0))total++;
  return total;
 }
 // Appends to the living horde; existing walkers and indices are untouched.
 int spawn_wave(const PackedInt32Array &cells,const PackedInt32Array &types){
  ERR_FAIL_COND_V(cells.size()!=types.size(),0);
  int total=0;
  if(grid.empty()||lost)return 0;
  for(int k=0;k<cells.size();k++)if(add_walker(cells[k],types[k]))total++;
  return total;
 }
 // One converted resident, in place, even when no building is reachable.
 bool spawn_infected(int tile){
  return !grid.empty()&&!lost&&add_walker(tile,0,true);
 }
 // Same order as snapshot(), dead walkers included.
 PackedInt32Array kinds()const{
  PackedInt32Array out;out.resize(mob.size());int32_t *p=out.ptrw();
  for(const auto &z:mob)*p++=z.kind;
  return out;
 }
 PackedInt32Array nearest(int tile,int current)const{
  PackedInt32Array out;
  if(tile<0||tile>=int(grid.size())||grid[tile].dist<0)return out;
  Route r=choose(tile,current);
  out.push_back(grid[r.hit].owner);out.push_back(grid[tile].dist-1);out.push_back(r.hit);out.push_back(r.next);
  return out;
 }
 // Minimum, range and radius in 1/100 tile; flight and reload in ticks;
 // damage at the centre and at the edge.
 void tune_catapult(const PackedInt32Array &s){
  ERR_FAIL_COND(s.size()!=7);
  for(int i=0;i<7;++i)ERR_FAIL_COND(s[i]<=0);
  ERR_FAIL_COND(s[0]>=s[1]||s[6]>s[5]);
  cat_min=s[0]/100.f;cat_range=std::min(N*100,s[1])/100.f;cat_radius=s[2]/100.f;
  cat_flight=s[3];cat_reload=s[4];cat_damage=s[5];cat_edge=s[6];
 }
 // Call after configure or sync_layout. One top-left tile per building ID,
 // -1 for other buildings. Existing clocks and airborne rocks are kept.
 void sync_catapults(const PackedInt32Array &anchors){
  ERR_FAIL_COND(anchors.size()!=int64_t(buildings.size()));
  catapults.clear();
  for(int i=1;i<anchors.size();i++){
   int at=anchors[i];auto &b=buildings[i];
   if(at<0||at>=L){b.catapult=-1;continue;}
   // Built during a battle: load first, so selling cannot skip a reload.
   // A crew returning to work resumes the clock it left behind.
   if(!b.armed&&tick>0)b.cool=cat_reload;
   b.armed=true;b.catapult=at;catapults.push_back(i);
  }
 }
 // Call after configure, sync_layout and staffing changes. One top-left tile
 // of a 2x2 footprint per building ID, -1 for other or unstaffed buildings.
 // Only the active lists change; clocks pause and resume where they were.
 // A coil that loses its crew or power also loses its charge.
 void sync_industrial(const PackedInt32Array &machine_indices,const PackedInt32Array &tesla_indices){
  ERR_FAIL_COND(machine_indices.size()!=int64_t(buildings.size()));
  ERR_FAIL_COND(tesla_indices.size()!=int64_t(buildings.size()));
  machines.clear();coils.clear();
  for(int i=1;i<int(buildings.size());i++){
   int gun=machine_indices[i],coil=tesla_indices[i];auto &b=buildings[i];
   b.machine=gun>=0&&gun<L?gun:-1;
   b.coil=coil>=0&&coil<L?coil:-1;
   if(b.machine>=0)machines.push_back(i);
   if(b.coil>=0)coils.push_back(i);
   else b.charge=0;
  }
 }
 // Results of the latest step: [id, origin x, y, impact x, y]...
 PackedFloat32Array rock_launches()const{return launches;}
 // Results of the latest step: [-id, walker, remaining health]...
 PackedInt32Array rock_hits()const{return impacts;}
 // Spitter shots of the latest step: [origin x, y, target x, y]...
 // Their damage is already part of the building events of that step.
 PackedFloat32Array spits()const{return spat;}
 // Call once per wave, after configure and sync_industrial: ticks stored
 // before the battle, by building ID. Coils that are off stay empty.
 void load_coils(const PackedInt32Array &stored){
  ERR_FAIL_COND(stored.size()!=int64_t(buildings.size()));
  for(int i:coils)buildings[i].charge=std::max(0,std::min(int(stored[i]),int(COIL_RELOAD)));
 }
 // Stored ticks of a coil, 0..COIL_RELOAD. Zero when switched off.
 int coil_charge(int id)const{
  if(id<1||id>=int(buildings.size()))return 0;
  const auto &b=buildings[id];
  return b.coil>=0&&b.hp>0?b.charge:0;
 }
 // Call after configure or sync_layout: whole points by building ID. Without
 // this call new buildings have no armour. An unchanged value keeps its stored
 // fraction, so editing during a battle never rounds armour back up.
 void sync_armor(const PackedInt32Array &points){
  ERR_FAIL_COND(points.size()!=int64_t(buildings.size()));
  for(int i=1;i<int(buildings.size());i++){
   auto &b=buildings[i];
   int value=b.hp>0?std::clamp(int(points[i]),0,1000000):0;
   if(value!=plates(b))b.armor=value*ARMOR_UNIT;
  }
 }
 // Armour left after the latest step. Building events keep reporting health,
 // also for hits that only wear off armour.
 int building_armor(int id)const{
  return id<1||id>=int(buildings.size())?0:plates(buildings[id]);
 }
 int live_count()const{return alive;}
 // Walkers that left the wave because no building was reachable.
 int isolated_count()const{return isolated;}
 int max_attackers()const{return peak;}
 PackedInt32Array step(){
  PackedInt32Array events;
  launches.clear();impacts.clear();spat.clear();
  if(lost||grid.empty())return events;
  // Runs without living walkers too, so airborne rocks keep their timing.
  tick++;
  // Retire walkers without a route before targeting and sorting, which
  // both rely on a valid best.next. They free their cells for the queue.
  for(int n=0;n<int(mob.size());++n)if(mob[n].hp>0&&grid[mob[n].tile].dist<0){
   remove_from_cell(n);mob[n].hp=mob[n].armor=0;--alive;++isolated;
  }
  for(int id:towers)shoot(id,events);
  for(int id:machines)strafe(id,events);
  for(int id:coils)discharge(id,events);
  land_rocks();
  for(int id:catapults)launch(id);
  for(auto &b:buildings)b.hands=0;
  order.clear();
  for(int i=0;i<int(mob.size());++i)if(mob[i].hp>0){
   mob[i].move={};mob[i].role=0;order.push_back(i);
  }
  direct();
  for(int i:order){
   auto &z=mob[i];auto &c=grid[z.tile];
   z.key=c.dist-(z.p-center(z.tile)).dot(center(c.best.next)-center(z.tile));
   if(c.relief)z.key-=1.2f;
   if(z.role){
    float line=float(grid[mouths[z.gate].cell].dist);
    z.key=z.role==1?std::min(z.key,line):std::max(z.key,line+.5f);
   }
  }
  std::sort(order.begin(),order.end(),[&](int a,int b){
   float da=mob[a].key,db=mob[b].key;return da==db?a<b:da<db;
  });
  for(int i=0;i<int(order.size());++i)mob[order[i]].place=i;
  bool dirty=false;
  // One hit on a standing building, by claw or by spit. Callers check its
  // health first, so a destroyed building reports zero only once.
  auto strike=[&](Walker &z,int id,int tile){
   constexpr int rhythm[6]={0,20,36,12,48,36};
   auto &b=buildings[id];
   z.cool=z.kind?rhythm[z.kind]:reload;batter(b,z.claw,z.kind==3);
   events.push_back(id);events.push_back(tile);events.push_back(b.hp);
   if(b.hp)return;
   if(id==1)lost=true;
   else dirty=true;
  };
  for(int n:order){
   auto &z=mob[n];
   if(z.cool>0)--z.cool;
   auto &c=grid[z.tile];if(c.dist<=0)continue;
   Route r=choose(z.tile,z.target);
   int id=grid[r.hit].owner;if(!id)continue;
   z.target=id;
   // A spitter follows the common route and settles once its tile is in range
   // and in plain view. Spitting takes no melee slot. In contact it claws
   // under the shared cap and spits only while that cap is full.
   if(z.kind==4){
    auto &b=buildings[id];
    bool touch=c.dist==1&&closest(z.p,r.hit).length()<=R+.10f;
    if((!touch||b.hands>=limit)&&sees(z.p,r.hit,id)){
     Vec to=center(r.hit);
     if(!z.cool&&b.hp>0){
      spat.push_back(z.p.x);spat.push_back(z.p.y);
      spat.push_back(to.x);spat.push_back(to.y);
      strike(z,id,r.hit);
      if(lost)break;
     }
     if(touch||may_settle(z)){
      z.slip=z.hold=z.shift=0;z.frame=facing(to-z.p);
      continue;
     }
    }
   }
   if(c.dist==1 && closest(z.p,r.hit).length()<=R+.10f){
    z.slip=0;z.hold=0;z.frame=facing(center(r.hit)-center(z.tile));auto &b=buildings[id];
    if(b.hp<=0)continue;
    if(b.hands>=limit){sidestep(z,n,id);continue;}
    peak=std::max(peak,++b.hands);
    if(z.cool)continue;
    strike(z,id,r.hit);
    if(lost)break;
   }else{
    z.shift=0;
    Vec dir=c.dist==1?center(r.hit)-center(z.tile):z.role?guide(n):steer(z,r,id);
    Vec heading=z.role==2?center(mouths[z.gate].cell)-z.p:dir;
    if(z.role||c.neck)z.slip=0;
    else divert(z,n,dir);
    if(z.slip>0){
     if(c.dist>1)dir=(z.side*.89f+dir*.28f)*.59f;
     --z.slip;
    }else if(c.dist>2&&z.role!=1&&(z.role==2||z.stuck>(c.neck?6:2)
             ||(!c.neck&&outlook(z.tile)>CROWDED)))dir=spread(n,dir);
    Vec wanted=z.v*.54f+dir*(.46f*z.speed);
    if(c.edge&&!c.relief&&!z.role)wanted=keep_out(z,wanted);
    z.move=avoid(n,wanted);
    if(z.move.length()>.008f){
     // Keep looking ahead while backing off to make room.
     int face=facing(wanted.dot(heading)<0?heading:wanted);
     if(face!=z.next_frame){z.hold=0;z.next_frame=face;}
     if(++z.hold>=3)z.frame=face;
    }
   }
  }
  for(int n:order){
   auto &z=mob[n];
   float moved=z.move.length();
   z.v=z.move;z.p=z.p+z.move;z.travel+=moved;
   z.stuck=moved<.35f*z.speed?std::min(60,z.stuck+1):std::max(0,z.stuck-2);
   int cell=int(z.p.y)*N+int(z.p.x);
   if(cell!=z.tile){
    remove_from_cell(n);z.tile=cell;grid[cell].crowd.push_back(n);
   }
  }
  if(dirty&&!lost){
   for(auto &b:buildings)if(b.hp==0)for(int i:b.tiles)grid[i].owner=0;
   rebuild();
  }
  return events;
 }
 // One packed transfer per tick, including dead units so shot indices stay valid.
 // The health field is armour plus health, as in the hit events.
 PackedFloat32Array snapshot() const{
  PackedFloat32Array a;a.resize(mob.size()*6);float *p=a.ptrw();
  for(const auto &z:mob){
   *p++=z.p.x;*p++=z.p.y;*p++=float(z.frame);*p++=float(z.hp+z.armor);*p++=float(z.cool);*p++=z.travel;
  }
  return a;
 }
};
static void init(ModuleInitializationLevel l){if(l==MODULE_INITIALIZATION_LEVEL_SCENE){GDREGISTER_CLASS(ValleySiege);}}
static void finish(ModuleInitializationLevel){}
extern "C" GDExtensionBool GDE_EXPORT siege_init(GDExtensionInterfaceGetProcAddress p,GDExtensionClassLibraryPtr lib,GDExtensionInitialization *i){
 GDExtensionBinding::InitObject obj(p,lib,i);
 obj.register_initializer(init);obj.register_terminator(finish);obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
 return obj.init();
}
