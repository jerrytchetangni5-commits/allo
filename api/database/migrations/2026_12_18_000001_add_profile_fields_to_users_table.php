<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Champs de profil attendus par la phase 2 (section 12 du plan) :
 * telephone (nul), langue de l'interface (fr, en, es), declaration de majorite.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->string('phone', 32)->nullable()->after('email');
            $table->string('language', 2)->default('fr')->after('password');
            $table->timestamp('adult_confirmed_at')->nullable()->after('language');
        });
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropColumn(['phone', 'language', 'adult_confirmed_at']);
        });
    }
};
