package com.eshop.demo.service;

import com.eshop.demo.dto.LoginRequest;
import com.eshop.demo.dto.LoginResponse;
import com.eshop.demo.dto.RegistroRequest;
import com.eshop.demo.dto.UsuarioResponse;
import com.eshop.demo.entity.Papel;
import com.eshop.demo.entity.Usuario;
import com.eshop.demo.exception.ConflitoException;
import com.eshop.demo.exception.CredenciaisInvalidasException;
import com.eshop.demo.exception.RecursoNaoEncontradoException;
import com.eshop.demo.repository.UsuarioRepository;
import com.eshop.demo.security.JwtService;
import lombok.RequiredArgsConstructor;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.Locale;

@Service
@RequiredArgsConstructor
public class AuthService {

    private final UsuarioRepository usuarioRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtService jwtService;

    @Transactional
    public UsuarioResponse registrar(RegistroRequest request) {
        String email = normalizarEmail(request.email());

        if (usuarioRepository.existsByEmail(email)) {
            throw new ConflitoException("E-mail já cadastrado.");
        }

        Usuario usuario = new Usuario();
        usuario.setNome(request.nome().trim());
        usuario.setEmail(email);
        usuario.setSenhaHash(passwordEncoder.encode(request.senha()));
        usuario.setPapel(Papel.CLIENTE);

        usuario = usuarioRepository.save(usuario);
        return paraResponse(usuario);
    }

    @Transactional(readOnly = true)
    public LoginResponse login(LoginRequest request) {
        String email = normalizarEmail(request.email());

        Usuario usuario = usuarioRepository.findByEmail(email)
                .orElseThrow(CredenciaisInvalidasException::new);

        if (!passwordEncoder.matches(request.senha(), usuario.getSenhaHash())) {
            throw new CredenciaisInvalidasException();
        }

        String token = jwtService.gerarToken(usuario);

        return new LoginResponse(
                token,
                "Bearer",
                usuario.getNome(),
                usuario.getEmail(),
                usuario.getPapel(),
                jwtService.extrairExpiracao(token)
        );
    }

    @Transactional(readOnly = true)
    public UsuarioResponse usuarioAtual(String email) {
        Usuario usuario = usuarioRepository.findByEmail(normalizarEmail(email))
                .orElseThrow(() -> new RecursoNaoEncontradoException("Usuário não encontrado."));
        return paraResponse(usuario);
    }

    private String normalizarEmail(String email) {
        return email.trim().toLowerCase(Locale.ROOT);
    }

    private UsuarioResponse paraResponse(Usuario usuario) {
        return new UsuarioResponse(usuario.getId(), usuario.getNome(), usuario.getEmail(), usuario.getPapel());
    }
}
