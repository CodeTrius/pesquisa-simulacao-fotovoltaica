clear; clc; close all;

a1=2*cosd(35)
b1=2*sind(35)
a2=5*cosd(160)
b2=5*sind(160)
a3=6*cosd(90)
b3=6*sind(90)

c1=a1/(a1^2+b1^2)
d1=-b1/(a1^2+b1^2)
c2=a2/(a2^2+b2^2)
d2=-b2/(a2^2+b2^2)
c3=a3/(a3^2+b3^2)
d3=-b3/(a3^2+b3^2)

e1=c1+c1
e2=d1+d1
e3=c1+c2
e4=d1+d2
e5=c3+c3+c2
e6=d3+d3+d2
e7=c1+c2+c3
e8=d1+d2+d3

f1=sqrt(e1^2+e2^2)
f2=sqrt(e3^2+e4^2)
f3=sqrt(e5^2+e6^2)
f4=sqrt(e7^2+e8^2)

g1=atan2d(e2, e1)
g2=atan2d(e4, e3)
g3=atan2d(e6, e5)
g4=atan2d(e8, e7)

ZA_modulo = 1 / f1
ZA_angulo = -g1

ZB_modulo = 1 / f2
ZB_angulo = -g2

ZC_modulo = 1 / f3
ZC_angulo = -g3

ZD_modulo = 1 / f4
ZC_angulo = -g4





