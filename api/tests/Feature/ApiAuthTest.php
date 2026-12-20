<?php

namespace Tests\Feature;

use Tests\TestCase;

/**
 * Une requete non authentifiee sur /api/* doit toujours repondre 401 en JSON,
 * avec ou sans en-tete Accept (sinon Laravel tente route('login') -> 500).
 */
class ApiAuthTest extends TestCase
{
    public function test_401_json_sans_entete_accept(): void
    {
        $response = $this->get('/api/user');

        $response->assertStatus(401);
        $response->assertHeader('Content-Type', 'application/json');
        $response->assertJsonPath('message', 'Unauthenticated.');
    }

    public function test_401_json_avec_entete_accept(): void
    {
        $this->getJson('/api/user')
            ->assertStatus(401)
            ->assertJsonPath('message', 'Unauthenticated.');
    }
}
