#include <openssl/ssl.h>
#include <openssl/evp.h>
#include <openssl/rand.h>
#include <openssl/crypto.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    const unsigned char expected[32]={
        0xba,0x78,0x16,0xbf,0x8f,0x01,0xcf,0xea,
        0x41,0x41,0x40,0xde,0x5d,0xae,0x22,0x23,
        0xb0,0x03,0x61,0xa3,0x96,0x17,0x7a,0x9c,
        0xb4,0x10,0xff,0x61,0xf2,0x00,0x15,0xad
    };

    unsigned char digest[EVP_MAX_MD_SIZE];

    unsigned int digest_length=0;

    if(!EVP_Digest(
        "abc",3,
        digest,&digest_length,
        EVP_sha256(),NULL
    )) return 1;

    if(digest_length!=32 ||
       memcmp(digest,expected,32)!=0)
        return 2;

    unsigned char random[32];

    if(RAND_bytes(random,sizeof(random))!=1)
        return 3;

    SSL_CTX *ctx=SSL_CTX_new(
        TLS_client_method()
    );

    if(!ctx) return 4;

    if(!SSL_CTX_set_min_proto_version(
        ctx,TLS1_3_VERSION
    )) return 5;

    SSL *ssl=SSL_new(ctx);

    if(!ssl) return 6;

    SSL_free(ssl);
    SSL_CTX_free(ctx);

    printf("Version: %s\n",
           OpenSSL_version(OPENSSL_VERSION));

    puts("SHA-256 known-answer test: PASS");
    puts("Random generation: PASS");
    puts("TLS 1.3 context lifecycle: PASS");

    return 0;
}
