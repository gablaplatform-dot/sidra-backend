package com.devcraft.gabla.gabla_mobile

import android.app.Activity
import android.content.pm.PackageManager
import com.google.android.gms.ads.AdError
import com.google.android.gms.ads.AdRequest
import com.google.android.gms.ads.FullScreenContentCallback
import com.google.android.gms.ads.LoadAdError
import com.google.android.gms.ads.MobileAds
import com.google.android.gms.ads.rewarded.RewardedAd
import com.google.android.gms.ads.rewarded.RewardedAdLoadCallback
import com.google.android.gms.ads.rewarded.ServerSideVerificationOptions
import com.google.android.ump.ConsentInformation
import com.google.android.ump.ConsentRequestParameters
import com.google.android.ump.UserMessagingPlatform
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal class RewardedCoinAds(private val activity: Activity) {
    private companion object {
        const val TEST_UNIT = "ca-app-pub-3940256099942544/5224354917"
        val unitPattern = Regex("ca-app-pub-[0-9]{16}/[0-9]{10}")
        val intentPattern = Regex("[A-Za-z0-9_-]{32}")
    }
    @Suppress("DEPRECATION")
    private val metadata = activity.packageManager.getApplicationInfo(
        activity.packageName, PackageManager.GET_META_DATA
    ).metaData
    private val mode = metadata?.getString("gabla.ADMOB_MODE").orEmpty()
    private val publisher = metadata?.getString("com.google.android.gms.ads.APPLICATION_ID")
        .orEmpty().substringBefore("~")
    private val consent by lazy { UserMessagingPlatform.getConsentInformation(activity) }
    private var consentResolved = false
    private var initialized = false
    private var ad: RewardedAd? = null
    private var pending: MethodChannel.Result? = null
    private var closed = false

    fun refreshConsent() {
        if (mode !in setOf("test", "live")) return
        consent.requestConsentInfoUpdate(
            activity, ConsentRequestParameters.Builder().build(),
            { consentResolved = true },
            { consentResolved = true }
        )
    }

    private fun finish(value: String, error: Boolean = false) {
        val result = pending ?: return
        pending = null
        if (error) result.error(value, null, null) else result.success(value)
    }

    fun close() {
        closed = true
        ad = null
        finish("CLOSED", true)
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method == "mode") {
            result.success(mode)
            return
        }
        if (closed || mode !in setOf("test", "live")) {
            result.error("UNAVAILABLE", null, null)
            return
        }
        if (call.method == "privacyRequired") {
            result.success(consent.privacyOptionsRequirementStatus == ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED)
            return
        }
        if (call.method == "discard") {
            ad = null
            result.success(null)
            return
        }
        if (pending != null) {
            result.error("BUSY", null, null)
            return
        }
        when (call.method) {
            "privacy" -> UserMessagingPlatform.showPrivacyOptionsForm(activity) { error ->
                if (error == null) result.success(null) else result.error("CONSENT", null, null)
            }
            "prepare" -> {
                val unit = call.argument<String>("adUnitId").orEmpty()
                val valid = if (mode == "test") unit == TEST_UNIT else
                    unitPattern.matches(unit) && unit.substringBefore("/") == publisher && unit != TEST_UNIT
                if (!valid) { result.error("UNAVAILABLE", null, null); return }
                pending = result
                ad = null
                if (!consentResolved) { finish("CONSENT", true); return }
                UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity) { error ->
                    if (closed) return@loadAndShowConsentFormIfRequired
                    if (error != null || !consent.canRequestAds()) finish("CONSENT", true)
                    else if (initialized) load(unit)
                    else Thread {
                        MobileAds.initialize(activity.applicationContext) {
                            activity.runOnUiThread {
                                if (!closed) {
                                    initialized = true
                                    load(unit)
                                }
                            }
                        }
                    }.start()
                }
            }
            "show" -> {
                val loaded = ad
                val intent = call.argument<String>("intent").orEmpty()
                if (loaded == null || (mode == "live" && !intentPattern.matches(intent))) {
                    ad = null
                    result.error("UNAVAILABLE", null, null)
                    return
                }
                pending = result
                ad = null
                if (mode == "live") {
                    loaded.setServerSideVerificationOptions(
                        ServerSideVerificationOptions.Builder().setCustomData(intent).build()
                    )
                }
                var earned = false
                loaded.fullScreenContentCallback = object : FullScreenContentCallback() {
                    override fun onAdDismissedFullScreenContent() = finish(if (earned) "earned" else "dismissed")
                    override fun onAdFailedToShowFullScreenContent(error: AdError) = finish("UNAVAILABLE", true)
                }
                loaded.show(activity) { earned = true }
            }
            else -> result.notImplemented()
        }
    }

    private fun load(unit: String) {
        RewardedAd.load(activity, unit, AdRequest.Builder().build(), object : RewardedAdLoadCallback() {
            override fun onAdFailedToLoad(error: LoadAdError) = finish("UNAVAILABLE", true)
            override fun onAdLoaded(loaded: RewardedAd) {
                if (closed) return
                ad = loaded
                finish("ready")
            }
        })
    }
}
