<?php

use App\Http\Controllers\AuthController;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;

// Sante : utilisee par les scripts de dev et le client de test.
Route::get('/health', fn () => response()->json([
    'status' => 'ok',
    'time' => now()->toIso8601String(),
]));

Route::prefix('auth')->group(function () {
    // Inscription : 10 par minute et par IP (anti-abus).
    Route::post('register', [AuthController::class, 'register'])->middleware('throttle:10,1');
    // Connexion : 5 par minute et par IP (section 5 du plan).
    Route::post('login', [AuthController::class, 'login'])->middleware('throttle:5,1');
    Route::post('logout', [AuthController::class, 'logout'])->middleware('auth:sanctum');
});

Route::middleware('auth:sanctum')->group(function () {
    Route::get('/me', [AuthController::class, 'me']);
    Route::patch('/me', [AuthController::class, 'updateMe']);

    // Alias historique conserve pour les scripts existants.
    Route::get('/user', fn (Request $request) => new \App\Http\Resources\UserResource($request->user()));
});
