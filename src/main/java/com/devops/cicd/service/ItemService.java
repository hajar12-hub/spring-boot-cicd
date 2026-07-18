package com.devops.cicd.service;

import com.devops.cicd.model.Item;
import org.springframework.stereotype.Service;

import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicLong;

@Service
public class ItemService {

    private final List<Item> items = new ArrayList<>();
    private final AtomicLong idSequence = new AtomicLong(1);

    public ItemService() {
        items.add(new Item(idSequence.getAndIncrement(), "Sample Item", "Seeded for demo"));
    }

    public List<Item> findAll() {
        return List.copyOf(items);
    }

    public Optional<Item> findById(Long id) {
        return items.stream()
                .filter(item -> item.getId().equals(id))
                .findFirst();
    }

    public Item create(Item item) {
        Item created = new Item(idSequence.getAndIncrement(), item.getName(), item.getDescription());
        items.add(created);
        return created;
    }
}
