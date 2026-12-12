package com.cinemacore.app.data.api.apis

import com.cinemacore.app.data.api.infrastructure.CollectionFormats.*
import retrofit2.http.*
import retrofit2.Response
import okhttp3.RequestBody
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

import com.cinemacore.app.data.api.models.Error
import com.cinemacore.app.data.api.models.Page
import com.cinemacore.app.data.api.models.Rankings200Response
import com.cinemacore.app.data.api.models.Search200Response
import com.cinemacore.app.data.api.models.TrendingSearches200Response

interface BrowseApi {
    /**
     * GET v1/home
     * Landing rails
     * 
     * Responses:
     *  - 200: Landing sections
     *  - 502: Provider call failed
     *
     * @return [Page]
     */
    @GET("v1/home")
    suspend fun home(): Response<Page>

    /**
     * GET v1/rankings
     * One page of the provider&#39;s ranked list
     * 
     * Responses:
     *  - 200: Ranked titles with the category chips the provider names
     *  - 502: Provider call failed
     *
     * @param category  (optional, default to "all")
     * @param page  (optional, default to 1)
     * @return [Rankings200Response]
     */
    @GET("v1/rankings")
    suspend fun rankings(@Query("category") category: kotlin.String? = "all", @Query("page") page: kotlin.Int? = 1): Response<Rankings200Response>

    /**
     * GET v1/search
     * Search titles
     * 
     * Responses:
     *  - 200: Matching subjects
     *  - 400: Typed error envelope
     *  - 502: Provider call failed
     *
     * @param q 
     * @return [Search200Response]
     */
    @GET("v1/search")
    suspend fun search(@Query("q") q: kotlin.String): Response<Search200Response>

    /**
     * GET v1/search/suggestions
     * Type-ahead suggestions
     * 
     * Responses:
     *  - 200: Type-ahead terms for the query
     *  - 400: Typed error envelope
     *  - 502: Provider call failed
     *
     * @param q 
     * @return [TrendingSearches200Response]
     */
    @GET("v1/search/suggestions")
    suspend fun searchSuggestions(@Query("q") q: kotlin.String): Response<TrendingSearches200Response>

    /**
     * GET v1/search/trending
     * Words the provider is currently trending
     * 
     * Responses:
     *  - 200: Hot search words; an empty list hides the block
     *  - 502: Provider call failed
     *
     * @return [TrendingSearches200Response]
     */
    @GET("v1/search/trending")
    suspend fun trendingSearches(): Response<TrendingSearches200Response>

}
