package com.projectplayer.onyx_push

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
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

    /** « Les Marées noires est prêt » remplace « Prêt dans 9 min ». */
    @Test
    fun aRequestKeepsItsNotificationToTheEnd() {
        val progress = notice("request_progress").copy(thread = "request:7")
        val ready = notice("request_ready").copy(thread = "request:7")
        assertEquals(notificationId("maison_1", progress), notificationId("maison_1", ready))
        assertNotEquals(notificationId("maison_1", ready), notificationId("maison_1", ready.copy(thread = "request:8")))
    }

    @Test
    fun withoutAPosterTheStepsAndFactsAreWritten() {
        val told = notice("request_ready").copy(
            steps = listOf(
                Notice.Step("Demandée", "20:41", STEP_DONE), Notice.Step("Prête", null, "todo"),
            ),
            facts = listOf(Notice.Fact("Durée", "2 h 11")),
        )
        assertEquals("Bonne séance.\nDemandée 20:41\nDurée : 2 h 11", expandedText(told, "Bonne séance."))
    }

    /** « Prêt vers 15:42 » privait de l'affiche tout le téléchargement. */
    @Test
    fun aDownloadShowsItsPosterAndARefusalItsReason() {
        assertTrue(fitsUnderPicture(notice(KIND_PROGRESS), "Dragons · Film\nPrêt vers 15:42"))
        assertTrue(fitsUnderPicture(notice("request_ready"), "Dragons · Film"))
        assertFalse(fitsUnderPicture(notice("request_declined"), "Dragons · Film\nPas de place"))
    }

    /** Un pourcentage arrive toutes les quatre secondes : balayée, elle ne revient pas. */
    @Test
    fun aSweptDownloadStaysAwayUntilTheNextStep() {
        val tick = notice(KIND_PROGRESS).copy(quiet = true)
        assertTrue(wasSwept(tick, shown = false, known = true))
        assertFalse(wasSwept(tick, shown = true, known = true))
        assertFalse(wasSwept(notice(KIND_PROGRESS), shown = false, known = true))
        assertFalse(wasSwept(notice("request_ready"), shown = false, known = true))
    }

    /** Annoncé pendant la nuit, il s'est fondu dans le résumé : sa barre reste à montrer. */
    @Test
    fun aDownloadNeverShownIsNotTakenForASweptOne() {
        assertFalse(wasSwept(notice(KIND_PROGRESS).copy(quiet = true), shown = false, known = false))
    }

    @Test
    fun aDownloadStaysWhenItIsOpened() {
        assertFalse(leavesOnceOpened(notice(KIND_PROGRESS).copy(progress = 42)))
        assertFalse(leavesOnceOpened(notice("request_stalled").copy(progress = 42)))
        assertTrue(leavesOnceOpened(notice("request_ready")))
    }

    /** « — sur Chez Paul » ne s'ajoute que si le groupe l'a demandé. */
    @Test
    fun theServerIsNamedOnlyWhenAsked() {
        val pattern = "{0} — sur Chez Paul"
        assertEquals("texte", shownBody(notice("request_ready"), pattern))
        assertEquals("texte — sur Chez Paul", shownBody(notice("request_ready").copy(nameServer = true), pattern))
        assertEquals("texte", shownBody(notice("request_ready").copy(nameServer = true), null))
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
