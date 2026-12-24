package com.projectplayer.onyx_push

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Test

class NoticeTest {
    private fun notice(kind: String, id: Int = 0, tmdb: Int = 1399) =
        Notice(kind, id, "titre", "texte", "tv", tmdb, null)

    /** La même valeur est vérifiée côté Dart par `app/test/push_sync_test.dart`. */
    @Test
    fun aNewRequestHasTheIdentifierTheAppGivesIt() {
        assertEquals(EXPECTED, notificationId("maison_1", notice(KIND_NEW_REQUEST, id = 42)))
    }

    @Test
    fun anUpdateReplacesThePreviousOneOfTheSameTitle() {
        val approved = notificationId("maison_1", notice("request_update"))
        assertEquals(approved, notificationId("maison_1", notice("request_update")))
        assertNotEquals(approved, notificationId("maison_1", notice("request_update", tmdb = 603)))
        assertNotEquals(approved, notificationId("maison_2", notice("request_update")))
    }

    @Test
    fun aPosterIsATmdbPathOrAFullAddress() {
        assertEquals("https://image.tmdb.org/t/p/w342/got.jpg", posterUrl("/got.jpg"))
        assertEquals("https://exemple.test/a.jpg", posterUrl("https://exemple.test/a.jpg"))
        assertNull(posterUrl(" "))
        assertNull(posterUrl(null))
    }

    private companion object {
        const val EXPECTED = 253435197
    }
}
