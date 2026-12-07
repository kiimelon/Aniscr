#define LIBSSH_STATIC

#include <libssh/libssh.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    if(ssh_init()!=SSH_OK)
        return 1;

    ssh_session session=ssh_new();

    if(!session) return 2;

    const char *host="127.0.0.1";
    const char *user="aniscr";

    unsigned int port=22;

    if(ssh_options_set(
        session,SSH_OPTIONS_HOST,host
    )!=SSH_OK) return 3;

    if(ssh_options_set(
        session,SSH_OPTIONS_USER,user
    )!=SSH_OK) return 4;

    if(ssh_options_set(
        session,SSH_OPTIONS_PORT,&port
    )!=SSH_OK) return 5;

    ssh_key key=NULL;

    if(ssh_pki_generate(
        SSH_KEYTYPE_ED25519,
        0,
        &key
    )!=SSH_OK) return 6;

    if(!key || !ssh_key_is_private(key))
        return 7;

    ssh_key_free(key);

    ssh_free(session);

    printf("libssh version: %s\n",
           ssh_version(0));

    ssh_finalize();

    puts("SSH session lifecycle: PASS");
    puts("Ed25519 key generation: PASS");

    return 0;
}
