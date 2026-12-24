package com.cinemacore.app.data.api.apis

import com.cinemacore.app.data.api.infrastructure.CollectionFormats.*
import retrofit2.http.*
import retrofit2.Response
import okhttp3.RequestBody
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

import com.cinemacore.app.data.api.models.Error
import com.cinemacore.app.data.api.models.LiveChannel
import com.cinemacore.app.data.api.models.LiveChannelPage
import com.cinemacore.app.data.api.models.LiveCountries200Response

interface AddonLiveTvApi {
    /**
     * GET v1/addons/live/channels/{id}
     * Live TV channel detail
     * 
     * Responses:
     *  - 200: Channel with streams
     *  - 502: Provider call failed
     *
     * @param id 
     * @return [LiveChannel]
     */
    @GET("v1/addons/live/channels/{id}")
    suspend fun liveChannel(@Path("id") id: kotlin.String): Response<LiveChannel>

    /**
     * GET v1/addons/live/channels
     * Live TV channels for a country
     * 
     * Responses:
     *  - 200: One channel page; empty items is the designed region state
     *  - 502: Provider call failed
     *
     * @param country 
     * @param page  (optional, default to 1)
     * @return [LiveChannelPage]
     */
    @GET("v1/addons/live/channels")
    suspend fun liveChannels(@Query("country") country: kotlin.String, @Query("page") page: kotlin.Int? = 1): Response<LiveChannelPage>

    /**
     * GET v1/addons/live/countries
     * Live TV countries (mounted only when enabled)
     * 
     * Responses:
     *  - 200: Countries
     *  - 502: Provider call failed
     *
     * @return [LiveCountries200Response]
     */
    @GET("v1/addons/live/countries")
    suspend fun liveCountries(): Response<LiveCountries200Response>

}
