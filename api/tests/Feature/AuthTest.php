<?php

namespace Tests\Feature;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Hash;
use Tests\TestCase;

class AuthTest extends TestCase
{
    use RefreshDatabase;

    private function payload(array $overrides = []): array
    {
        return array_merge([
            'name' => 'Camille Martin',
            'email' => 'camille@example.com',
            'password' => 'motdepasse123',
            'password_confirmation' => 'motdepasse123',
            'language' => 'fr',
            'adult_confirmed' => true,
        ], $overrides);
    }

    public function test_register_cree_un_compte_et_un_jeton(): void
    {
        $response = $this->postJson('/api/auth/register', $this->payload());

        $response->assertStatus(201)
            ->assertJsonPath('user.email', 'camille@example.com')
            ->assertJsonPath('user.language', 'fr')
            ->assertJsonStructure(['user' => ['id', 'name', 'email', 'language', 'adult_confirmed_at'], 'token']);

        $user = User::firstWhere('email', 'camille@example.com');
        $this->assertNotNull($user);
        $this->assertNotNull($user->adult_confirmed_at);
        $this->assertSame('fr', $user->language);
        $this->assertTrue(Hash::check('motdepasse123', $user->password));
    }

    public function test_register_exige_la_declaration_de_majorite(): void
    {
        $response = $this->postJson('/api/auth/register', $this->payload(['adult_confirmed' => false]));

        $response->assertStatus(422)
            ->assertJsonPath('code', 'validation_failed')
            ->assertJsonValidationErrors('adult_confirmed');

        $this->assertNull(User::firstWhere('email', 'camille@example.com'));
    }

    public function test_register_refuse_une_langue_hors_perimetre(): void
    {
        $this->postJson('/api/auth/register', $this->payload(['language' => 'de']))
            ->assertStatus(422)
            ->assertJsonValidationErrors('language');
    }

    public function test_register_refuse_un_email_deja_pris(): void
    {
        User::factory()->create(['email' => 'camille@example.com']);

        $this->postJson('/api/auth/register', $this->payload())
            ->assertStatus(422)
            ->assertJsonValidationErrors('email');
    }

    public function test_login_renvoie_un_jeton(): void
    {
        User::factory()->create([
            'email' => 'camille@example.com',
            'password' => 'motdepasse123',
        ]);

        $this->postJson('/api/auth/login', [
            'email' => 'camille@example.com',
            'password' => 'motdepasse123',
        ])
            ->assertOk()
            ->assertJsonPath('user.email', 'camille@example.com')
            ->assertJsonStructure(['user' => ['id', 'name'], 'token']);
    }

    public function test_login_refuse_un_mauvais_mot_de_passe(): void
    {
        User::factory()->create([
            'email' => 'camille@example.com',
            'password' => 'motdepasse123',
        ]);

        $this->postJson('/api/auth/login', [
            'email' => 'camille@example.com',
            'password' => 'mauvais',
        ])
            ->assertStatus(401)
            ->assertJsonPath('code', 'invalid_credentials');
    }

    public function test_login_est_limite_a_cinq_tentatives_par_minute(): void
    {
        User::factory()->create(['email' => 'camille@example.com']);

        for ($i = 0; $i < 5; $i++) {
            $this->postJson('/api/auth/login', [
                'email' => 'camille@example.com',
                'password' => 'mauvais',
            ]);
        }

        $this->postJson('/api/auth/login', [
            'email' => 'camille@example.com',
            'password' => 'mauvais',
        ])->assertStatus(429);
    }

    public function test_me_renvoie_le_profil_du_jeton(): void
    {
        $user = User::factory()->create(['language' => 'es']);
        $token = $user->createToken('test')->plainTextToken;

        $this->withHeader('Authorization', "Bearer {$token}")
            ->getJson('/api/me')
            ->assertOk()
            ->assertJsonPath('data.email', $user->email)
            ->assertJsonPath('data.language', 'es');
    }

    public function test_me_sans_jeton_renvoie_401_json(): void
    {
        $this->getJson('/api/me')
            ->assertStatus(401)
            ->assertJsonPath('code', 'unauthenticated');
    }

    public function test_patch_me_modifie_le_profil(): void
    {
        $user = User::factory()->create(['language' => 'fr']);
        $token = $user->createToken('test')->plainTextToken;

        $this->withHeader('Authorization', "Bearer {$token}")
            ->patchJson('/api/me', ['name' => 'Nouveau Nom', 'language' => 'en'])
            ->assertOk()
            ->assertJsonPath('data.name', 'Nouveau Nom')
            ->assertJsonPath('data.language', 'en');

        $this->assertSame('en', $user->refresh()->language);
    }

    public function test_changement_de_mot_de_passe_exige_l_ancien(): void
    {
        $user = User::factory()->create(['password' => 'motdepasse123']);
        $token = $user->createToken('test')->plainTextToken;

        $this->withHeader('Authorization', "Bearer {$token}")
            ->patchJson('/api/me', [
                'password' => 'nouveaumotdepasse',
                'password_confirmation' => 'nouveaumotdepasse',
                'current_password' => 'faux',
            ])
            ->assertStatus(422)
            ->assertJsonValidationErrors('current_password');
    }

    public function test_logout_revoque_le_jeton_courant(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('test')->plainTextToken;

        $this->withHeader('Authorization', "Bearer {$token}")
            ->postJson('/api/auth/logout')
            ->assertOk()
            ->assertJsonPath('code', 'logged_out');

        $this->app['auth']->forgetGuards();

        $this->withHeader('Authorization', "Bearer {$token}")
            ->getJson('/api/me')
            ->assertStatus(401);
    }

    public function test_health_repond_ok(): void
    {
        $this->getJson('/api/health')
            ->assertOk()
            ->assertJsonPath('status', 'ok');
    }
}
