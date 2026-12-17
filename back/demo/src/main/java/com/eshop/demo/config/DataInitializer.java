package com.eshop.demo.config;

import com.eshop.demo.entity.Papel;
import com.eshop.demo.entity.Usuario;
import com.eshop.demo.repository.UsuarioRepository;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.CommandLineRunner;
import org.springframework.dao.DataAccessException;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Component;

import java.util.Locale;

@Slf4j
@Component
public class DataInitializer implements CommandLineRunner {

    private final UsuarioRepository usuarioRepository;
    private final PasswordEncoder passwordEncoder;
    private final String adminEmail;
    private final String adminPassword;

    public DataInitializer(UsuarioRepository usuarioRepository,
                           PasswordEncoder passwordEncoder,
                           @Value("${app.admin.email}") String adminEmail,
                           @Value("${app.admin.password}") String adminPassword) {
        this.usuarioRepository = usuarioRepository;
        this.passwordEncoder = passwordEncoder;
        this.adminEmail = adminEmail;
        this.adminPassword = adminPassword;
    }

    @Override
    public void run(String... args) {
        String email = adminEmail.trim().toLowerCase(Locale.ROOT);

        // Com 3 replicas do backend subindo juntas, as tres podem
        // passar pelo existsByEmail antes de qualquer INSERT. A
        // constraint uk_usuario_email garante que so uma vence; as
        // outras recebem DataAccessException. Nesse caso, basta
        // confirmar que o ADMIN ja existe e seguir.
        for (int attempt = 1; attempt <= 3; attempt++) {
            try {
                if (usuarioRepository.existsByEmail(email)) {
                    return;
                }

                Usuario admin = new Usuario();
                admin.setNome("Administrador");
                admin.setEmail(email);
                admin.setSenhaHash(passwordEncoder.encode(adminPassword));
                admin.setPapel(Papel.ADMIN);
                usuarioRepository.saveAndFlush(admin);

                log.info("Usuário ADMIN inicial criado com o e-mail {}", email);
                return;
            } catch (DataAccessException ex) {
                if (usuarioRepository.existsByEmail(email)) {
                    log.info("Usuário ADMIN {} já existe (criado por outra réplica).", email);
                    return;
                }
                if (attempt == 3) {
                    throw ex;
                }
                log.warn("Falha ao criar o ADMIN (tentativa {}); repetindo em 1s: {}",
                        attempt, ex.getMessage());
                try {
                    Thread.sleep(1000);
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                    throw ex;
                }
            }
        }
    }
}
