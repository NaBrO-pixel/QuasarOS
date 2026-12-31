/* Authorization Services (docs/REAL_APPLICATIONS.md R4b, RD-9): references
 * are made and freed; no right is granted. Negative cases: rights asked
 * for at creation and later, a NULL rights set, a NULL or freed
 * reference, and a second free. */
#include <Security/Security.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    AuthorizationRef ref = NULL;
    printf("create, no reference wanted: %d\n", (int)AuthorizationCreate(NULL, NULL, 0, NULL));
    OSStatus st = AuthorizationCreate(NULL, NULL, 0, &ref);
    printf("create: %d, reference %s\n", (int)st, ref ? "made" : "NULL");

    AuthorizationRights none = {0, NULL};
    AuthorizationRights *granted = (AuthorizationRights *)&none;
    printf("copy no rights: %d, granted %s\n", (int)AuthorizationCopyRights(ref, &none, NULL, 0, &granted), granted ? "set" : "NULL");

    const char *tool = "/bin/sh";
    AuthorizationItem item = {"system.privilege.admin", strlen(tool), (void *)tool, 0};
    AuthorizationRights admin = {1, &item};
    fflush(stdout);
    printf("copy admin right: %d\n", (int)AuthorizationCopyRights(ref, &admin, NULL, 0, NULL));
    printf("copy NULL rights: %d\n", (int)AuthorizationCopyRights(ref, NULL, NULL, 0, NULL));

    AuthorizationRef other = (AuthorizationRef)&item;
    fflush(stdout);
    printf("create with rights: %d", (int)AuthorizationCreate(&admin, NULL, 0, &other));
    printf(", reference %s\n", other ? "made" : "NULL");

    printf("free: %d\n", (int)AuthorizationFree(ref, 0));
    fflush(stdout);
    printf("free again: %d\n", (int)AuthorizationFree(ref, 0));
    fflush(stdout);
    printf("copy after free: %d\n", (int)AuthorizationCopyRights(ref, &none, NULL, 0, NULL));
    fflush(stdout);
    printf("free NULL: %d\n", (int)AuthorizationFree(NULL, 0));
    printf("success is %d\n", errAuthorizationSuccess);
    return 0;
}
