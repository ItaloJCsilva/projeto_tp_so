package com.eshop.demo.service;

import com.eshop.demo.dto.ItemPedidoRequest;
import com.eshop.demo.dto.ItemPedidoResponse;
import com.eshop.demo.dto.PedidoRequest;
import com.eshop.demo.dto.PedidoResponse;
import com.eshop.demo.entity.ItemPedido;
import com.eshop.demo.entity.Pedido;
import com.eshop.demo.entity.Produto;
import com.eshop.demo.entity.StatusPedido;
import com.eshop.demo.entity.Usuario;
import com.eshop.demo.exception.RecursoNaoEncontradoException;
import com.eshop.demo.exception.RegraDeNegocioException;
import com.eshop.demo.repository.PedidoRepository;
import com.eshop.demo.repository.ProdutoRepository;
import com.eshop.demo.repository.UsuarioRepository;
import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.LocalDateTime;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
public class PedidoService {

    private final PedidoRepository pedidoRepository;
    private final ProdutoRepository produtoRepository;
    private final UsuarioRepository usuarioRepository;

    @Transactional
    public PedidoResponse criar(PedidoRequest request, String email) {
        Usuario usuario = usuarioRepository.findByEmail(email)
                .orElseThrow(() -> new RecursoNaoEncontradoException("Usuário autenticado não encontrado."));

        Map<Long, Integer> quantidades = new LinkedHashMap<>();
        for (ItemPedidoRequest item : request.itens()) {
            quantidades.merge(item.produtoId(), item.quantidade(), Integer::sum);
        }

        Map<Long, Produto> produtosPorId = produtoRepository.findAllById(quantidades.keySet())
                .stream()
                .collect(Collectors.toMap(Produto::getId, Function.identity()));

        for (Long produtoId : quantidades.keySet()) {
            if (!produtosPorId.containsKey(produtoId)) {
                throw new RecursoNaoEncontradoException("Produto não encontrado: " + produtoId + ".");
            }
        }

        Pedido pedido = new Pedido();
        pedido.setUsuario(usuario);
        pedido.setData(LocalDateTime.now());
        pedido.setStatus(StatusPedido.CRIADO);

        BigDecimal total = BigDecimal.ZERO;

        for (Map.Entry<Long, Integer> entrada : quantidades.entrySet()) {
            Produto produto = produtosPorId.get(entrada.getKey());
            int quantidade = entrada.getValue();

            if (produto.getEstoque() < quantidade) {
                throw new RegraDeNegocioException(
                        "Estoque insuficiente para o produto '" + produto.getNome()
                                + "'. Disponível: " + produto.getEstoque()
                                + ", solicitado: " + quantidade + ".");
            }

            produto.setEstoque(produto.getEstoque() - quantidade);

            BigDecimal precoUnitario = produto.getPrecoPix() != null
                    ? produto.getPrecoPix()
                    : produto.getPreco();

            ItemPedido item = new ItemPedido();
            item.setProduto(produto);
            item.setQuantidade(quantidade);
            item.setPrecoUnitario(precoUnitario);
            pedido.adicionarItem(item);

            total = total.add(precoUnitario.multiply(BigDecimal.valueOf(quantidade)));
        }

        pedido.setTotal(total.setScale(2, RoundingMode.HALF_UP));
        Pedido pedidoSalvo = pedidoRepository.save(pedido);

        return paraResponse(pedidoSalvo);
    }

    @Transactional(readOnly = true)
    public List<PedidoResponse> listarMeus(String email) {
        return pedidoRepository.findByUsuarioEmailOrderByDataDesc(email)
                .stream()
                .map(this::paraResponse)
                .toList();
    }

    private PedidoResponse paraResponse(Pedido pedido) {
        List<ItemPedidoResponse> itens = pedido.getItens().stream()
                .map(item -> new ItemPedidoResponse(
                        item.getProduto().getId(),
                        item.getProduto().getNome(),
                        item.getQuantidade(),
                        item.getPrecoUnitario(),
                        item.getPrecoUnitario()
                                .multiply(BigDecimal.valueOf(item.getQuantidade()))
                                .setScale(2, RoundingMode.HALF_UP)))
                .toList();

        return new PedidoResponse(
                pedido.getId(),
                pedido.getData(),
                pedido.getTotal(),
                pedido.getStatus(),
                itens
        );
    }
}
