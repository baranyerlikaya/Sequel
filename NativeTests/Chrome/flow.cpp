// Silver aperture. A smooth asymmetric annulus with a twisting elliptic cross section.
#include <cmath>
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <vector>
using namespace std;
double sq(double x){return x*x;}
double strip(double d,double w){return exp(-sq(d/w));}
int main(int argc,char**argv){
 const int n=atoi(argv[1]),frames=atoi(argv[2]),icon=atoi(argv[3]);
 vector<unsigned char> rgba(n*n*4);
 for(int i=0;i<frames;i++){
  double t=i*2*M_PI/frames;
  for(int j=0;j<n;j++)for(int l=0;l<n;l++){
   double x=(l+.5)*2/n-1,y=(j+.5)*2/n-1;
   double a=atan2(y,x),r=hypot(x,y);
   double p=3*a+.83+.45*sin(t),q=2*a-1+t;
   double outer=.739+.074*cos(p)+.039*sin(q);
   double inner=.265+.046*cos(p-1.83)+.032*sin(a+t);
   double center=(outer+inner)/2,width=(outer-inner)/2;
   double d=(r-center)/width;
   double c=2+7*strip(r,.57);
   bool inside=abs(d)<1;
   if(inside){
    double od=-.222*sin(p)+.078*cos(q),id=-.138*sin(p-1.83)+.032*cos(a+t);
    double slope=(od+id+d*(od-id))*.5;
    double thick=.226+.052*sin(p-.4);
    double z=sqrt(1-d*d);
    double dr=-thick*d/(width*z)+.36*sin(p+.84);
    double da=(.156*cos(p-.4)*z+.315*cos(p+.84)+1.08*cos(p+.84)*(r-center)-.18*sin(p+.84)*(od+id)-slope*(dr-.36*sin(p+.84)))/r;
    double u=(-dr*x+da*y)/r,v=(-dr*y-da*x)/r,s=1/(1+u*u+v*v);
    double X=2*u*s,Y=2*v*s,Z=2*s-1;
    double h=.81*Y+.45*X+.29*Z+.12*sin(t+2*X);
    double b=.8*X-.4*Y+.2*Z;
    c=12+30*strip(h,.62)+164*strip(h+.62,.3)+107*strip(h+.42,.096)
      +186*strip(h-.58,.21)+92*strip(h-.42,.056)+83*strip(h-.88,.07)
      +124*strip(b+.74,.103)+56*strip(b-.66,.16)+147*pow(1-sqrt(s),2);
    c*=.75+.25*clamp(.6+.7*sin(p+.84)+.4*d,0.,1.);
   }
   int k=(j*n+l)*4;
   rgba[k]=rgba[k+1]=rgba[k+2]=clamp(c,0.,255.);
   rgba[k+3]=inside||icon?255:0;
  }
  fwrite(rgba.data(),1,rgba.size(),stdout);
 }
}
