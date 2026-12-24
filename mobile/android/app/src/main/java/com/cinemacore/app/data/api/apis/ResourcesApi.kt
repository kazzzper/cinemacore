package com.cinemacore.app.data.api.apis

import com.cinemacore.app.data.api.infrastructure.CollectionFormats.*
import retrofit2.http.*
import retrofit2.Response
import okhttp3.RequestBody
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

import com.cinemacore.app.data.api.models.Error
import com.cinemacore.app.data.api.models.Resources200Response

interface ResourcesApi {

    /**
    * enum for parameter kind
    */
    enum class KindResources(val value: kotlin.String) {
        @SerialName(value = "movie") MOVIE("movie"),
        @SerialName(value = "series") SERIES("series")
    }

    /**
     * GET v1/resources
     * Downloadable files found by enabled resource detectors
     * Files that enabled resource detectors find for a title. &#x60;url&#x60; is the detector&#39;s download page (gate), never a direct file link: the final link is bound to the requesting device and expires, so the device resolves the gate at download time. An empty list is a normal answer. A &#x60;kind&#x60; of &#x60;download&#x60; must never be handed to the player. 
     * Responses:
     *  - 200: Detected download resources; an empty list when none match
     *  - 400: Typed error envelope
     *  - 502: Provider call failed
     *
     * @param title 
     * @param year  (optional)
     * @param season  (optional)
     * @param episode  (optional)
     * @param kind  (optional)
     * @return [Resources200Response]
     */
    @GET("v1/resources")
    suspend fun resources(@Query("title") title: kotlin.String, @Query("year") year: kotlin.Int? = null, @Query("season") season: kotlin.Int? = null, @Query("episode") episode: kotlin.Int? = null, @Query("kind") kind: KindResources? = null): Response<Resources200Response>

}
