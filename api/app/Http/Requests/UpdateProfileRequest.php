<?php

namespace App\Http\Requests;

use Illuminate\Foundation\Http\FormRequest;

class UpdateProfileRequest extends FormRequest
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
            'name' => ['sometimes', 'string', 'max:100'],
            'phone' => ['sometimes', 'nullable', 'string', 'max:32'],
            'language' => ['sometimes', 'string', 'in:fr,en,es'],
            // Changement de mot de passe : l'ancien est exige.
            'current_password' => ['required_with:password', 'string', 'current_password'],
            'password' => ['sometimes', 'string', 'min:8', 'confirmed'],
        ];
    }

    /**
     * @return array<string, string>
     */
    public function messages(): array
    {
        return [
            'language.in' => 'La langue doit etre fr, en ou es.',
            'current_password.current_password' => 'Le mot de passe actuel est incorrect.',
        ];
    }
}
