<?php

namespace App\Http\Controllers;

use App\Http\Requests\LoginRequest;
use App\Http\Requests\RegisterRequest;
use App\Http\Requests\UpdateProfileRequest;
use App\Http\Resources\UserResource;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\Hash;

class AuthController extends Controller
{
    /** POST /api/auth/register */
    public function register(RegisterRequest $request): JsonResponse
    {
        $user = User::create([
            'name' => $request->string('name')->trim()->value(),
            'email' => $request->string('email')->lower()->trim()->value(),
            'phone' => $request->input('phone'),
            'password' => $request->string('password')->value(),
            'language' => $request->string('language')->value(),
            'adult_confirmed_at' => now(),
        ]);

        return response()->json([
            'user' => new UserResource($user),
            'token' => $this->issueToken($user, $request->input('device_name')),
        ], Response::HTTP_CREATED);
    }

    /** POST /api/auth/login */
    public function login(LoginRequest $request): JsonResponse
    {
        $user = User::where('email', strtolower(trim($request->string('email')->value())))->first();

        if (! $user || ! Hash::check($request->string('password')->value(), $user->password)) {
            return response()->json([
                'code' => 'invalid_credentials',
                'message' => 'Identifiants invalides.',
            ], Response::HTTP_UNAUTHORIZED);
        }

        return response()->json([
            'user' => new UserResource($user),
            'token' => $this->issueToken($user, $request->input('device_name')),
        ]);
    }

    /** POST /api/auth/logout — revoque le jeton courant seulement. */
    public function logout(Request $request): JsonResponse
    {
        $request->user()->currentAccessToken()?->delete();

        return response()->json(['code' => 'logged_out', 'message' => 'Deconnecte.'], Response::HTTP_OK);
    }

    /** GET /api/me */
    public function me(Request $request): UserResource
    {
        return new UserResource($request->user());
    }

    /** PATCH /api/me */
    public function updateMe(UpdateProfileRequest $request): UserResource
    {
        $user = $request->user();

        $data = $request->safe()->only(['name', 'phone', 'language', 'password']);

        if (array_key_exists('password', $data)) {
            // current_password est deja verifie par la regle de validation.
            unset($data['password']);
            $user->password = $request->string('password')->value();
        }

        $user->fill($data)->save();

        return new UserResource($user->refresh());
    }

    private function issueToken(User $user, ?string $deviceName): string
    {
        $name = $deviceName !== null && trim($deviceName) !== '' ? trim($deviceName) : 'api';

        return $user->createToken($name)->plainTextToken;
    }
}
