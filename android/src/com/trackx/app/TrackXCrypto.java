package com.trackx.app;

import java.math.BigInteger;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.AlgorithmParameters;
import java.security.KeyFactory;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.MessageDigest;
import java.security.PublicKey;
import java.security.interfaces.ECPublicKey;
import java.security.spec.ECGenParameterSpec;
import java.security.spec.ECParameterSpec;
import java.security.spec.ECPoint;
import java.security.spec.ECPublicKeySpec;
import java.util.Arrays;
import java.util.concurrent.atomic.AtomicLong;
import javax.crypto.Cipher;
import javax.crypto.KeyAgreement;
import javax.crypto.spec.GCMParameterSpec;
import javax.crypto.spec.SecretKeySpec;

/**
 * Zero-dependency ECDH P-256 (secp256r1) + SHA-256 + AES-256-GCM session crypto.
 * Wire-compatible with macOS CryptoKit P256.KeyAgreement + AES.GCM.
 */
public final class TrackXCrypto {
    private static final byte[] NONCE_P2M = new byte[]{'P', '2', 'M', 0};
    private static final byte[] NONCE_M2P = new byte[]{'M', '2', 'P', 0};

    private final SecretKeySpec aesKey;
    private final AtomicLong sendSeq = new AtomicLong(0);

    public TrackXCrypto(byte[] keyBytes) {
        this.aesKey = new SecretKeySpec(keyBytes, "AES");
    }

    public static KeyPair generateEphemeralP256() throws Exception {
        KeyPairGenerator kpg = KeyPairGenerator.getInstance("EC");
        kpg.initialize(new ECGenParameterSpec("secp256r1"));
        return kpg.generateKeyPair();
    }

    /** Export P-256 public key as 65-byte ANSI X9.63 uncompressed point (0x04 || X || Y). */
    public static byte[] encodeX963(PublicKey pub) {
        ECPublicKey ec = (ECPublicKey) pub;
        byte[] x = toFixed32(ec.getW().getAffineX());
        byte[] y = toFixed32(ec.getW().getAffineY());
        byte[] out = new byte[65];
        out[0] = 0x04;
        System.arraycopy(x, 0, out, 1, 32);
        System.arraycopy(y, 0, out, 33, 32);
        return out;
    }

    /** Import 65-byte ANSI X9.63 uncompressed P-256 public key. */
    public static PublicKey decodeX963(byte[] bytes) throws Exception {
        if (bytes == null || bytes.length != 65 || bytes[0] != 0x04) {
            throw new IllegalArgumentException("Invalid P-256 X9.63 public key");
        }
        byte[] xBytes = Arrays.copyOfRange(bytes, 1, 33);
        byte[] yBytes = Arrays.copyOfRange(bytes, 33, 65);
        ECPoint w = new ECPoint(new BigInteger(1, xBytes), new BigInteger(1, yBytes));
        AlgorithmParameters params = AlgorithmParameters.getInstance("EC");
        params.init(new ECGenParameterSpec("secp256r1"));
        ECParameterSpec spec = params.getParameterSpec(ECParameterSpec.class);
        KeyFactory kf = KeyFactory.getInstance("EC");
        return kf.generatePublic(new ECPublicKeySpec(w, spec));
    }

    public static TrackXCrypto deriveSession(KeyPair myPair, byte[] peerX963, String macCode, String phoneCode) throws Exception {
        PublicKey peerPub = decodeX963(peerX963);
        KeyAgreement ka = KeyAgreement.getInstance("ECDH");
        ka.init(myPair.getPrivate());
        ka.doPhase(peerPub, true);
        byte[] shared = ka.generateSecret();

        MessageDigest sha256 = MessageDigest.getInstance("SHA-256");
        sha256.update(shared);
        sha256.update(macCode.getBytes(StandardCharsets.UTF_8));
        sha256.update(phoneCode.getBytes(StandardCharsets.UTF_8));
        return new TrackXCrypto(sha256.digest());
    }

    private static byte[] makeNonce(byte[] prefix, long seq) {
        ByteBuffer buf = ByteBuffer.allocate(12);
        buf.put(prefix);
        buf.putLong(seq);
        return buf.array();
    }

    /** Encrypt plaintext into [8-byte seq][ciphertext + 16-byte GCM tag]. */
    public byte[] encryptPacket(byte[] plaintext) throws Exception {
        long seq = sendSeq.incrementAndGet();
        byte[] nonce = makeNonce(NONCE_P2M, seq);
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.ENCRYPT_MODE, aesKey, new GCMParameterSpec(128, nonce));
        byte[] ctAndTag = cipher.doFinal(plaintext);

        ByteBuffer out = ByteBuffer.allocate(8 + ctAndTag.length);
        out.putLong(seq);
        out.put(ctAndTag);
        return out.array();
    }

    /** Decrypt [8-byte seq][ciphertext + 16-byte GCM tag] sent from Mac to Phone. */
    public byte[] decryptPacket(byte[] packet) throws Exception {
        if (packet.length < 24) {
            throw new IllegalArgumentException("Packet too short");
        }
        ByteBuffer buf = ByteBuffer.wrap(packet);
        long seq = buf.getLong();
        byte[] ctAndTag = new byte[packet.length - 8];
        buf.get(ctAndTag);
        byte[] nonce = makeNonce(NONCE_M2P, seq);
        Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
        cipher.init(Cipher.DECRYPT_MODE, aesKey, new GCMParameterSpec(128, nonce));
        return cipher.doFinal(ctAndTag);
    }

    private static byte[] toFixed32(BigInteger bi) {
        byte[] raw = bi.toByteArray();
        if (raw.length == 32) return raw;
        byte[] out = new byte[32];
        if (raw.length > 32) {
            System.arraycopy(raw, raw.length - 32, out, 0, 32);
        } else {
            System.arraycopy(raw, 0, out, 32 - raw.length, raw.length);
        }
        return out;
    }
}
