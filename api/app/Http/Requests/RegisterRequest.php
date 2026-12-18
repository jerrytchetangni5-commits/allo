<?php

namespace App\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;

class RegisterRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    /**
     * @return array<string, mixed>
     */
    public function rules(): array
    {
        return [
            'name' => ['required', 'string', 'max:100'],
            'email' => ['required', 'string', 'email', 'max:255', 'unique:users,email'],
            'phone' => ['nullable', 'string', 'max:32'],
            'password' => ['required', 'string', 'min:8', 'confirmed'],
            'language' => ['required', 'string', 'in:fr,en,es'],
            // Declaration de majorite obligatoire (section 5 du plan).
            'adult_confirmed' => ['required', 'accepted'],
        ];
    }

    /**
     * @return array<string, string>
     */
    public function messages(): array
    {
        return [
            'adult_confirmed.accepted' => 'Vous devez confirmer etre majeur pour creer un compte.',
            'language.in' => 'La langue doit etre fr, en ou es.',
        ];
    }
}
