/* Quasar SDK: the math functions of Quasar's libSystem subset. Written
 * for Quasar from the C standard; declares only what Quasar provides. */
#ifndef QUASAR_MATH_H
#define QUASAR_MATH_H

#include <quasar/_types.h>

QUASAR_BEGIN

double sqrt(double x);
double floor(double x);
double ceil(double x);
double fabs(double x);
double pow(double x, double y);
double sin(double x);
double cos(double x);

QUASAR_END

#endif
