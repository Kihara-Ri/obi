// 以稳定的子树隔离 Context 通知，逐组统计真实的 React 渲染。
import {createElement, Fragment} from 'react';
import {createRoot} from 'react-dom/client';
import {flushSync} from 'react-dom';
import {AppProvider, useLedger, useShelf, useFeedback, useNavigation, useAppearance, useGallery} from '../../src/state/AppContext';
import type {AppCtx} from '../../src/state/AppContext';

const subscriptions = [useLedger, useShelf, useFeedback, useNavigation, useAppearance, useGallery];
const counts = subscriptions.map(() => 0);
const children = createElement(Fragment, null, ...subscriptions.map((useSlice, i) => {
  function Consumer() {
    useSlice();
    counts[i]++;
    return null;
  }
  return createElement(Consumer, {key: i});
}));
const root = createRoot(document.createElement('div'));
let value = {} as AppCtx;
function update(change: Partial<AppCtx>) {
  value = {...value, ...change};
  flushSync(() => root.render(createElement(AppProvider, {value, children})));
  return [...counts];
}
const snapshots = [
  update({}), update({query: 'LP'}), update({query: 'LP'}), update({theme: 'dark'}),
  update({page: 'gallery'}), update({twinSyncError: 'offline'}), update({toast: () => {}}),
  update({refresh: async () => {}}),
];
root.unmount();
Object.assign(window, {snapshots});
