package com.projectplayer.onyx_player_android

import androidx.media3.extractor.ExtractorsFactory
import kotlin.test.Test
import kotlin.test.assertEquals

/// Les réglages d'`ExtractorsFactory` sont des méthodes `default` Java : celle
/// que l'enveloppe n'écrit pas garde le corps de l'interface, qui ne fait rien.
/// Le réglage se perd alors sans erreur. La 1.11.1 en a ajouté une
/// (`setParseHagcMetadata`) : la prochaine doit se voir ici.
class ResyncingExtractorsFactoryTest {

    @Test
    fun `chaque reglage de la fabrique est relaye et pas laisse au defaut`() {
        val relayed = ResyncingExtractorsFactory::class.java.declaredMethods
            .map { it.name to it.parameterTypes.toList() }
            .toSet()
        val forgotten = ExtractorsFactory::class.java.methods
            .filter { it.isDefault }
            .filter { (it.name to it.parameterTypes.toList()) !in relayed }
            .map { it.name }

        assertEquals(emptyList(), forgotten)
    }
}
