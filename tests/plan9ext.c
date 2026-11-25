/* native Plan 9 C with clang -fplan9-extensions: unnamed members, named by
 * their type, and a pointer converted to one at any offset and depth; with
 * libc's QLock as the tree uses it */
#include <u.h>
#include <libc.h>

typedef struct Ref Ref;
struct Ref { long ref; };

typedef struct Inner Inner;
struct Inner { char pad[12]; Ref; };

typedef struct Obj Obj;
struct Obj {
	char name[20];
	QLock;
	Inner;
	int n;
};

static long incref(Ref *r) { return ++r->ref; }
static Ref *asref(Obj *o) { return o; }	/* return: &o->Inner.Ref */

static int fails;

static void
check(char *what, void *got, void *want)
{
	if(got != want){
		print("plan9ext: FAIL %s: %p, want %p\n", what, got, want);
		fails++;
	}
}

void
main(int, char**)
{
	Obj o;
	QLock *q;

	memset(&o, 0, sizeof o);
	q = &o;					/* assignment */
	check("QLock", q, &o.QLock);
	check("Inner.Ref", asref(&o), &o.Inner.Ref);
	check("by type", &o.Ref, &o.Inner.Ref);
	incref(&o);				/* argument, depth 2 */
	incref(&o);
	if(o.ref != 2){
		print("plan9ext: FAIL ref %ld\n", o.ref);
		fails++;
	}
	qlock(&o);				/* libc's QLock in a struct */
	o.n = canqlock(&o);			/* held: 0 */
	qunlock(&o);
	if(o.n != 0 || !canqlock(&o)){
		print("plan9ext: FAIL qlock\n");
		fails++;
	}
	qunlock(&o);
	if(fails)
		exits("fail");
	q = &o;
	print("plan9ext: QLock at %d, Ref at %d\n",
		(int)((char*)q - (char*)&o), (int)((char*)asref(&o) - (char*)&o));
	exits(nil);
}
