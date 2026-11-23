package com.sunvine.scanner

import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.Signature
import java.security.spec.ECGenParameterSpec

/** Holds the proof-of-possession key. Only the server can accept its attestation. */
internal class InstallationKey {
    private val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    fun enroll(challenge: ByteArray): List<ByteArray> {
        require(Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            "This Android version does not support key attestation."
        }
        require(challenge.size == 32) { "Invalid server challenge." }
        val generator = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")
        generator.initialize(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
                .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                .setDigests(KeyProperties.DIGEST_SHA256)
                .setAttestationChallenge(challenge)
                .build()
        )
        try {
            if (store.containsAlias(alias)) store.deleteEntry(alias)
            generator.generateKeyPair()
            val chain = checkNotNull(store.getCertificateChain(alias))
            check(chain.size >= 2) { "This device did not provide an attestation chain." }
            return chain.map { it.encoded }
        } catch (error: Exception) {
            if (store.containsAlias(alias)) store.deleteEntry(alias)
            throw error
        }
    }

    fun sign(proof: ByteArray): ByteArray {
        require(proof.size == 32) { "Invalid proof digest." }
        val entry = store.getEntry(alias, null) as? KeyStore.PrivateKeyEntry
            ?: error("Installation key has not been created.")
        return Signature.getInstance("SHA256withECDSA").run {
            initSign(entry.privateKey)
            update(proof)
            sign()
        }
    }

    private companion object {
        const val alias = "sunvine.stock.installation.v1"
    }
}
