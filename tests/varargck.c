/*
 * #pragma varargck with the system's own libc.h (tests/native.sh): one
 * mismatch, %d for a long, and no other warning (vlong, %r, %%, a flag).
 */
#include <u.h>
#include <libc.h>

void
main(void)
{
	long l = 1;
	vlong v = 2;

	print("%d %lld %r %% %,d\n", l, v, 3);
	exits(nil);
}
