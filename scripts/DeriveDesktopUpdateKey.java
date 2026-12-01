import java.io.ByteArrayInputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.PrivateKey;
import java.util.Arrays;
import java.util.Base64;
import java.util.HexFormat;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

final class DeriveDesktopUpdateKey {
    private static final String ANDROID_SIGNER =
            "a2ec7957ee651c464aaf978810e5613791ec1b342b23a714fbbc65a3e31bb95d";
    private static final byte[] CONTEXT =
            "Amir3M/POL desktop update signing Ed25519 seed v1".getBytes(StandardCharsets.UTF_8);

    public static void main(String[] args) throws Exception {
        byte[] keystore = Base64.getDecoder().decode(required("KEYSTORE").replaceAll("\\s", ""));
        char[] password = required("PASSWORD").toCharArray();
        byte[] key = null;
        byte[] seed = null;
        try {
            KeyStore store = KeyStore.getInstance("PKCS12");
            store.load(new ByteArrayInputStream(keystore), password);
            var certificate = store.getCertificate("debug");
            if (certificate == null || !MessageDigest.isEqual(
                    MessageDigest.getInstance("SHA-256").digest(certificate.getEncoded()),
                    HexFormat.of().parseHex(ANDROID_SIGNER))) {
                throw new IllegalStateException("The Android signing certificate has changed");
            }
            if (!(store.getKey("debug", password) instanceof PrivateKey privateKey)) {
                throw new IllegalStateException("The Android signing key is missing");
            }
            // Derive from the private key rather than the PKCS#12 container,
            // so changing its salt or password does not change desktop trust.
            key = privateKey.getEncoded();
            Mac hmac = Mac.getInstance("HmacSHA256");
            hmac.init(new SecretKeySpec(key, "HmacSHA256"));
            seed = hmac.doFinal(CONTEXT);
            String encoded = Base64.getEncoder().encodeToString(seed);
            System.out.println("::add-mask::" + encoded);
            Path file = Files.createTempFile(Path.of(required("RUNNER_TEMP")),
                    "amir-desktop-update-", ".signing-key");
            try {
                Files.writeString(file, encoded + "\n");
                Files.writeString(Path.of(required("GITHUB_ENV")),
                        "AMIR_DESKTOP_UPDATE_KEY_FILE=" + file + "\n", StandardOpenOption.APPEND);
            } catch (Exception failure) {
                Files.deleteIfExists(file);
                throw failure;
            }
        } finally {
            Arrays.fill(keystore, (byte) 0);
            Arrays.fill(password, '\0');
            if (key != null) Arrays.fill(key, (byte) 0);
            if (seed != null) Arrays.fill(seed, (byte) 0);
        }
    }

    private static String required(String name) {
        String value = System.getenv(name);
        if (value == null || value.isEmpty()) {
            throw new IllegalStateException("The release environment lacks " + name);
        }
        return value;
    }
}
